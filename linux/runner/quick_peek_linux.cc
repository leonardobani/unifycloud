#include "quick_peek_linux.h"

#include <cairo.h>
#include <dlfcn.h>
#include <glib.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {

constexpr char kPdfChannelName[] = "dev.leonardobani.unifycloud/quick_peek_pdf";
constexpr char kVideoMethodChannelName[] =
    "dev.leonardobani.unifycloud/quick_peek_video";
constexpr char kVideoEventChannelName[] =
    "dev.leonardobani.unifycloud/quick_peek_video_events";
constexpr int kMaxPdfRenderDimension = 2400;

// ---------------------------------------------------------------------------
// Minimal Poppler-GLib ABI declarations loaded via dlopen("libpoppler-glib.so.8")
// ---------------------------------------------------------------------------
struct PopplerApi {
  void* handle = nullptr;
  bool attempted = false;
  bool available = false;

  void* (*document_new_from_file)(const char* uri,
                                  const char* password,
                                  GError** error) = nullptr;
  int (*document_get_n_pages)(void* doc) = nullptr;
  void* (*document_get_page)(void* doc, int index) = nullptr;
  void (*page_get_size)(void* page, double* width, double* height) = nullptr;
  void (*page_render)(void* page, cairo_t* cr) = nullptr;

  bool EnsureLoaded() {
    if (attempted) return available;
    attempted = true;
    handle = dlopen("libpoppler-glib.so.8", RTLD_LAZY);
    if (!handle) return false;
    document_new_from_file = reinterpret_cast<decltype(document_new_from_file)>(
        dlsym(handle, "poppler_document_new_from_file"));
    document_get_n_pages = reinterpret_cast<decltype(document_get_n_pages)>(
        dlsym(handle, "poppler_document_get_n_pages"));
    document_get_page = reinterpret_cast<decltype(document_get_page)>(
        dlsym(handle, "poppler_document_get_page"));
    page_get_size = reinterpret_cast<decltype(page_get_size)>(
        dlsym(handle, "poppler_page_get_size"));
    page_render = reinterpret_cast<decltype(page_render)>(
        dlsym(handle, "poppler_page_render"));
    available = document_new_from_file && document_get_n_pages &&
                document_get_page && page_get_size && page_render;
    return available;
  }
};

cairo_status_t CairoWriteVector(void* closure,
                                const unsigned char* data,
                                unsigned int length) {
  auto* out = static_cast<std::vector<uint8_t>*>(closure);
  out->insert(out->end(), data, data + length);
  return CAIRO_STATUS_SUCCESS;
}

// ---------------------------------------------------------------------------
// Minimal GStreamer 1.0 ABI declarations loaded via dlopen()
// ---------------------------------------------------------------------------
constexpr int kGstStateNull = 1;
constexpr int kGstStatePaused = 3;
constexpr int kGstStatePlaying = 4;
constexpr int kGstFormatTime = 3;
constexpr int kGstSeekFlagFlush = 1 << 0;
constexpr int kGstSeekFlagAccurate = 1 << 2;
constexpr int kGstSeekTypeSet = 1;
constexpr int kGstSeekTypeNone = 0;
constexpr int kGstMapRead = 1;
constexpr int64_t kGstNsecondPerMsecond = 1000000LL;

struct GstMapInfoCompat {
  void* memory;
  int flags;
  uint8_t* data;
  size_t size;
  size_t maxsize;
  void* user_data[4];
  void* gst_reserved[4];
};

struct GstApi {
  void* gst_handle = nullptr;
  void* app_handle = nullptr;
  bool attempted = false;
  bool available = false;

  void (*init)(int* argc, char*** argv) = nullptr;
  void* (*element_factory_make)(const char* factoryname,
                                const char* name) = nullptr;
  void* (*parse_bin_from_description)(const char* bin_description,
                                      gboolean ghost_unlinked_pads,
                                      GError** err) = nullptr;
  void* (*bin_get_by_name)(void* bin, const char* name) = nullptr;
  int (*element_set_state)(void* element, int state) = nullptr;
  gboolean (*element_query_position)(void* element,
                                     int format,
                                     int64_t* cur) = nullptr;
  gboolean (*element_query_duration)(void* element,
                                     int format,
                                     int64_t* duration) = nullptr;
  gboolean (*element_seek)(void* element,
                           double rate,
                           int format,
                           int flags,
                           int start_type,
                           int64_t start,
                           int stop_type,
                           int64_t stop) = nullptr;
  void* (*app_sink_try_pull_sample)(void* appsink, uint64_t timeout) = nullptr;
  void* (*sample_get_buffer)(void* sample) = nullptr;
  void* (*sample_get_caps)(void* sample) = nullptr;
  void* (*caps_get_structure)(const void* caps, unsigned int index) = nullptr;
  gboolean (*structure_get_int)(const void* structure,
                                const char* fieldname,
                                int* value) = nullptr;
  gboolean (*buffer_map)(void* buffer,
                         GstMapInfoCompat* info,
                         int flags) = nullptr;
  void (*buffer_unmap)(void* buffer, GstMapInfoCompat* info) = nullptr;
  void (*mini_object_unref)(void* mini_object) = nullptr;

  bool EnsureLoaded() {
    if (attempted) return available;
    attempted = true;
    gst_handle = dlopen("libgstreamer-1.0.so.0", RTLD_LAZY);
    app_handle = dlopen("libgstapp-1.0.so.0", RTLD_LAZY);
    if (!gst_handle || !app_handle) return false;

    init = reinterpret_cast<decltype(init)>(dlsym(gst_handle, "gst_init"));
    element_factory_make = reinterpret_cast<decltype(element_factory_make)>(
        dlsym(gst_handle, "gst_element_factory_make"));
    parse_bin_from_description =
        reinterpret_cast<decltype(parse_bin_from_description)>(
            dlsym(gst_handle, "gst_parse_bin_from_description"));
    bin_get_by_name = reinterpret_cast<decltype(bin_get_by_name)>(
        dlsym(gst_handle, "gst_bin_get_by_name"));
    element_set_state = reinterpret_cast<decltype(element_set_state)>(
        dlsym(gst_handle, "gst_element_set_state"));
    element_query_position = reinterpret_cast<decltype(element_query_position)>(
        dlsym(gst_handle, "gst_element_query_position"));
    element_query_duration = reinterpret_cast<decltype(element_query_duration)>(
        dlsym(gst_handle, "gst_element_query_duration"));
    element_seek = reinterpret_cast<decltype(element_seek)>(
        dlsym(gst_handle, "gst_element_seek"));
    app_sink_try_pull_sample =
        reinterpret_cast<decltype(app_sink_try_pull_sample)>(
            dlsym(app_handle, "gst_app_sink_try_pull_sample"));
    sample_get_buffer = reinterpret_cast<decltype(sample_get_buffer)>(
        dlsym(gst_handle, "gst_sample_get_buffer"));
    sample_get_caps = reinterpret_cast<decltype(sample_get_caps)>(
        dlsym(gst_handle, "gst_sample_get_caps"));
    caps_get_structure = reinterpret_cast<decltype(caps_get_structure)>(
        dlsym(gst_handle, "gst_caps_get_structure"));
    structure_get_int = reinterpret_cast<decltype(structure_get_int)>(
        dlsym(gst_handle, "gst_structure_get_int"));
    buffer_map = reinterpret_cast<decltype(buffer_map)>(
        dlsym(gst_handle, "gst_buffer_map"));
    buffer_unmap = reinterpret_cast<decltype(buffer_unmap)>(
        dlsym(gst_handle, "gst_buffer_unmap"));
    mini_object_unref = reinterpret_cast<decltype(mini_object_unref)>(
        dlsym(gst_handle, "gst_mini_object_unref"));

    available = init && element_factory_make && parse_bin_from_description &&
                bin_get_by_name && element_set_state &&
                element_query_position && element_query_duration &&
                element_seek && app_sink_try_pull_sample && sample_get_buffer &&
                sample_get_caps && caps_get_structure && structure_get_int &&
                buffer_map && buffer_unmap && mini_object_unref;
    if (available) {
      init(nullptr, nullptr);
    }
    return available;
  }
};

// ---------------------------------------------------------------------------
// Flutter FlPixelBufferTexture subclass for Linux GStreamer RGBA frames
// ---------------------------------------------------------------------------
G_DECLARE_FINAL_TYPE(QuickPeekVideoTexture,
                     quick_peek_video_texture,
                     QUICK_PEEK,
                     VIDEO_TEXTURE,
                     FlPixelBufferTexture)

struct _QuickPeekVideoTexture {
  FlPixelBufferTexture parent_instance;
  std::mutex* mutex;
  std::vector<uint8_t>* buffer;
  uint32_t width;
  uint32_t height;
};

G_DEFINE_TYPE(QuickPeekVideoTexture,
              quick_peek_video_texture,
              fl_pixel_buffer_texture_get_type())

static gboolean quick_peek_video_texture_copy_pixels(
    FlPixelBufferTexture* texture,
    const uint8_t** out_buffer,
    uint32_t* width,
    uint32_t* height,
    GError**) {
  auto* self = QUICK_PEEK_VIDEO_TEXTURE(texture);
  std::lock_guard<std::mutex> lock(*self->mutex);
  if (self->buffer->empty() || self->width == 0 || self->height == 0) {
    return FALSE;
  }
  *out_buffer = self->buffer->data();
  *width = self->width;
  *height = self->height;
  return TRUE;
}

static void quick_peek_video_texture_dispose(GObject* object) {
  auto* self = QUICK_PEEK_VIDEO_TEXTURE(object);
  delete self->buffer;
  self->buffer = nullptr;
  delete self->mutex;
  self->mutex = nullptr;
  G_OBJECT_CLASS(quick_peek_video_texture_parent_class)->dispose(object);
}

static void quick_peek_video_texture_class_init(
    QuickPeekVideoTextureClass* klass) {
  FL_PIXEL_BUFFER_TEXTURE_CLASS(klass)->copy_pixels =
      quick_peek_video_texture_copy_pixels;
  G_OBJECT_CLASS(klass)->dispose = quick_peek_video_texture_dispose;
}

static void quick_peek_video_texture_init(QuickPeekVideoTexture* self) {
  self->mutex = new std::mutex();
  self->buffer = new std::vector<uint8_t>();
  self->width = 0;
  self->height = 0;
}

QuickPeekVideoTexture* quick_peek_video_texture_new() {
  return QUICK_PEEK_VIDEO_TEXTURE(
      g_object_new(quick_peek_video_texture_get_type(), nullptr));
}

struct LinuxVideoPlayer {
  int id = 0;
  int64_t texture_id = 0;
  QuickPeekVideoTexture* texture = nullptr;
  void* playbin = nullptr;
  void* appsink = nullptr;
  double rate = 1.0;
  bool playing = false;
  bool looping = false;
  bool ready_emitted = false;
  int width = 0;
  int height = 0;
  guint frame_timer_id = 0;
  guint status_timer_id = 0;
};

}  // namespace

struct _QuickPeekLinuxBridge {
  FlTextureRegistrar* texture_registrar = nullptr;
  FlMethodChannel* pdf_channel = nullptr;
  FlMethodChannel* video_method_channel = nullptr;
  FlEventChannel* video_event_channel = nullptr;
  bool video_events_listening = false;

  PopplerApi poppler;
  GstApi gst;

  int next_pdf_id = 1;
  std::map<int, void*> pdf_docs;

  int next_player_id = 1;
  std::map<int, std::unique_ptr<LinuxVideoPlayer>> players;
};

namespace {

void EmitVideoEvent(QuickPeekLinuxBridge* bridge,
                    LinuxVideoPlayer* player,
                    const char* state_str,
                    const char* error_msg = nullptr) {
  if (!bridge || !bridge->video_events_listening ||
      !bridge->video_event_channel) {
    return;
  }
  int64_t pos_ns = 0;
  int64_t dur_ns = 0;
  if (player && player->playbin && bridge->gst.available) {
    bridge->gst.element_query_position(player->playbin, kGstFormatTime,
                                       &pos_ns);
    bridge->gst.element_query_duration(player->playbin, kGstFormatTime,
                                       &dur_ns);
  }
  g_autoptr(FlValue) ev = fl_value_new_map();
  fl_value_set_string_take(ev, "playerId",
                           fl_value_new_int(player ? player->id : -1));
  fl_value_set_string_take(ev, "state", fl_value_new_string(state_str));
  fl_value_set_string_take(
      ev, "positionMs",
      fl_value_new_int(std::max<int64_t>(0, pos_ns / kGstNsecondPerMsecond)));
  fl_value_set_string_take(
      ev, "durationMs",
      fl_value_new_int(std::max<int64_t>(0, dur_ns / kGstNsecondPerMsecond)));
  fl_value_set_string_take(ev, "bufferedMs", fl_value_new_int(0));
  fl_value_set_string_take(ev, "width",
                           fl_value_new_int(player ? player->width : 0));
  fl_value_set_string_take(ev, "height",
                           fl_value_new_int(player ? player->height : 0));
  if (error_msg != nullptr) {
    fl_value_set_string_take(ev, "error", fl_value_new_string(error_msg));
  }
  g_autoptr(GError) err = nullptr;
  fl_event_channel_send(bridge->video_event_channel, ev, nullptr, &err);
}

struct TimerCtx {
  QuickPeekLinuxBridge* bridge;
  int player_id;
};

gboolean OnVideoFrameTick(gpointer user_data) {
  auto* ctx = static_cast<TimerCtx*>(user_data);
  auto it = ctx->bridge->players.find(ctx->player_id);
  if (it == ctx->bridge->players.end()) {
    delete ctx;
    return G_SOURCE_REMOVE;
  }
  auto* player = it->second.get();
  if (!player->appsink || !ctx->bridge->gst.available) {
    return G_SOURCE_CONTINUE;
  }
  void* sample = ctx->bridge->gst.app_sink_try_pull_sample(player->appsink, 0);
  if (!sample) return G_SOURCE_CONTINUE;

  void* buffer = ctx->bridge->gst.sample_get_buffer(sample);
  void* caps = ctx->bridge->gst.sample_get_caps(sample);
  if (buffer && caps) {
    void* st = ctx->bridge->gst.caps_get_structure(caps, 0);
    int w = 0;
    int h = 0;
    if (st && ctx->bridge->gst.structure_get_int(st, "width", &w) &&
        ctx->bridge->gst.structure_get_int(st, "height", &h) && w > 0 &&
        h > 0) {
      GstMapInfoCompat map_info{};
      if (ctx->bridge->gst.buffer_map(buffer, &map_info, kGstMapRead)) {
        const size_t expected = static_cast<size_t>(w) * h * 4;
        if (map_info.data && map_info.size >= expected) {
          {
            std::lock_guard<std::mutex> lock(*player->texture->mutex);
            player->texture->buffer->assign(map_info.data,
                                            map_info.data + expected);
            player->texture->width = static_cast<uint32_t>(w);
            player->texture->height = static_cast<uint32_t>(h);
          }
          player->width = w;
          player->height = h;
          fl_texture_registrar_mark_texture_frame_available(
              ctx->bridge->texture_registrar, FL_TEXTURE(player->texture));
          if (!player->ready_emitted) {
            player->ready_emitted = true;
            EmitVideoEvent(ctx->bridge, player,
                           player->playing ? "playing" : "ready");
          }
        }
        ctx->bridge->gst.buffer_unmap(buffer, &map_info);
      }
    }
  }
  ctx->bridge->gst.mini_object_unref(sample);
  return G_SOURCE_CONTINUE;
}

gboolean OnVideoStatusTick(gpointer user_data) {
  auto* ctx = static_cast<TimerCtx*>(user_data);
  auto it = ctx->bridge->players.find(ctx->player_id);
  if (it == ctx->bridge->players.end()) {
    delete ctx;
    return G_SOURCE_REMOVE;
  }
  auto* player = it->second.get();
  if (player->playing) {
    EmitVideoEvent(ctx->bridge, player, "playing");
  }
  return G_SOURCE_CONTINUE;
}

void DisposeLinuxVideoPlayer(QuickPeekLinuxBridge* bridge, int player_id) {
  auto it = bridge->players.find(player_id);
  if (it == bridge->players.end()) return;
  auto player = std::move(it->second);
  bridge->players.erase(it);

  if (player->frame_timer_id != 0) {
    g_source_remove(player->frame_timer_id);
    player->frame_timer_id = 0;
  }
  if (player->status_timer_id != 0) {
    g_source_remove(player->status_timer_id);
    player->status_timer_id = 0;
  }
  if (player->playbin && bridge->gst.available) {
    bridge->gst.element_set_state(player->playbin, kGstStateNull);
    g_object_unref(player->playbin);
    player->playbin = nullptr;
  }
  if (player->appsink) {
    g_object_unref(player->appsink);
    player->appsink = nullptr;
  }
  if (player->texture && bridge->texture_registrar) {
    fl_texture_registrar_unregister_texture(bridge->texture_registrar,
                                            FL_TEXTURE(player->texture));
    g_object_unref(player->texture);
    player->texture = nullptr;
  }
}

void HandlePdfMethodCall(FlMethodChannel*,
                         FlMethodCall* method_call,
                         gpointer user_data) {
  auto* bridge = static_cast<QuickPeekLinuxBridge*>(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(GError) resp_err = nullptr;

  if (!bridge->poppler.EnsureLoaded()) {
    fl_method_call_respond_error(
        method_call, "UNAVAILABLE",
        "libpoppler-glib.so.8 is not installed on this system", nullptr,
        &resp_err);
    return;
  }

  if (g_strcmp0(method, "openDocument") == 0) {
    FlValue* path_val = args ? fl_value_lookup_string(args, "path") : nullptr;
    if (!path_val || fl_value_get_type(path_val) != FL_VALUE_TYPE_STRING) {
      fl_method_call_respond_error(method_call, "INVALID_ARGS", "Missing path",
                                   nullptr, &resp_err);
      return;
    }
    const char* raw_path = fl_value_get_string(path_val);
    g_autofree gchar* uri = g_filename_to_uri(raw_path, nullptr, nullptr);
    if (!uri) {
      fl_method_call_respond_error(method_call, "OPEN_FAILED", "Invalid path",
                                   nullptr, &resp_err);
      return;
    }
    g_autoptr(GError) pop_err = nullptr;
    void* doc = bridge->poppler.document_new_from_file(uri, nullptr, &pop_err);
    if (!doc) {
      const bool encrypted =
          pop_err && pop_err->message &&
          (g_strstr_len(pop_err->message, -1, "encrypted") != nullptr ||
           g_strstr_len(pop_err->message, -1, "password") != nullptr);
      fl_method_call_respond_error(
          method_call, encrypted ? "PASSWORD_REQUIRED" : "OPEN_FAILED",
          pop_err ? pop_err->message : "Unable to open PDF", nullptr,
          &resp_err);
      return;
    }

    int page_count = bridge->poppler.document_get_n_pages(doc);
    g_autoptr(FlValue) pages = fl_value_new_list();
    for (int i = 0; i < page_count; ++i) {
      void* page = bridge->poppler.document_get_page(doc, i);
      double w = 612.0;
      double h = 792.0;
      if (page) {
        bridge->poppler.page_get_size(page, &w, &h);
        g_object_unref(page);
      }
      g_autoptr(FlValue) dim = fl_value_new_map();
      fl_value_set_string_take(dim, "width", fl_value_new_float(w));
      fl_value_set_string_take(dim, "height", fl_value_new_float(h));
      fl_value_append(pages, dim);
    }

    int doc_id = bridge->next_pdf_id++;
    bridge->pdf_docs[doc_id] = doc;

    g_autoptr(FlValue) out = fl_value_new_map();
    fl_value_set_string_take(out, "docId", fl_value_new_int(doc_id));
    fl_value_set_string_take(out, "pageCount", fl_value_new_int(page_count));
    fl_value_set_string(out, "pages", pages);
    fl_method_call_respond_success(method_call, out, &resp_err);
    return;
  }

  if (g_strcmp0(method, "renderPage") == 0) {
    FlValue* doc_val = args ? fl_value_lookup_string(args, "docId") : nullptr;
    FlValue* page_val =
        args ? fl_value_lookup_string(args, "pageIndex") : nullptr;
    FlValue* width_val = args ? fl_value_lookup_string(args, "width") : nullptr;
    int doc_id = (doc_val && fl_value_get_type(doc_val) == FL_VALUE_TYPE_INT)
                     ? static_cast<int>(fl_value_get_int(doc_val))
                     : -1;
    int page_idx =
        (page_val && fl_value_get_type(page_val) == FL_VALUE_TYPE_INT)
            ? static_cast<int>(fl_value_get_int(page_val))
            : 0;
    int target_w =
        (width_val && fl_value_get_type(width_val) == FL_VALUE_TYPE_INT)
            ? static_cast<int>(fl_value_get_int(width_val))
            : 1080;
    target_w = std::max(64, std::min(target_w, kMaxPdfRenderDimension));

    auto it = bridge->pdf_docs.find(doc_id);
    if (it == bridge->pdf_docs.end()) {
      fl_method_call_respond_error(method_call, "NOT_OPEN", "PDF not open",
                                   nullptr, &resp_err);
      return;
    }

    void* page = bridge->poppler.document_get_page(it->second, page_idx);
    if (!page) {
      fl_method_call_respond_error(method_call, "OUT_OF_RANGE",
                                   "Invalid page index", nullptr, &resp_err);
      return;
    }
    double pw = 612.0;
    double ph = 792.0;
    bridge->poppler.page_get_size(page, &pw, &ph);
    double scale = static_cast<double>(target_w) / std::max(1.0, pw);
    int render_w = std::max(
        1, std::min(kMaxPdfRenderDimension, static_cast<int>(std::round(pw * scale))));
    int render_h = std::max(
        1, std::min(kMaxPdfRenderDimension, static_cast<int>(std::round(ph * scale))));

    cairo_surface_t* surface =
        cairo_image_surface_create(CAIRO_FORMAT_ARGB32, render_w, render_h);
    cairo_t* cr = cairo_create(surface);
    cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
    cairo_paint(cr);
    cairo_scale(cr, static_cast<double>(render_w) / std::max(1.0, pw),
                static_cast<double>(render_h) / std::max(1.0, ph));
    bridge->poppler.page_render(page, cr);
    cairo_destroy(cr);
    g_object_unref(page);

    std::vector<uint8_t> png_bytes;
    cairo_surface_write_to_png_stream(surface, CairoWriteVector, &png_bytes);
    cairo_surface_destroy(surface);

    g_autoptr(FlValue) bytes_val =
        fl_value_new_uint8_list(png_bytes.data(), png_bytes.size());
    fl_method_call_respond_success(method_call, bytes_val, &resp_err);
    return;
  }

  if (g_strcmp0(method, "closeDocument") == 0) {
    FlValue* doc_val = args ? fl_value_lookup_string(args, "docId") : nullptr;
    int doc_id = (doc_val && fl_value_get_type(doc_val) == FL_VALUE_TYPE_INT)
                     ? static_cast<int>(fl_value_get_int(doc_val))
                     : -1;
    auto it = bridge->pdf_docs.find(doc_id);
    if (it != bridge->pdf_docs.end()) {
      g_object_unref(it->second);
      bridge->pdf_docs.erase(it);
    }
    g_autoptr(FlValue) ok = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(method_call, ok, &resp_err);
    return;
  }

  fl_method_call_respond_not_implemented(method_call, &resp_err);
}

void HandleVideoMethodCall(FlMethodChannel*,
                           FlMethodCall* method_call,
                           gpointer user_data) {
  auto* bridge = static_cast<QuickPeekLinuxBridge*>(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(GError) resp_err = nullptr;

  if (g_strcmp0(method, "create") == 0) {
    if (!bridge->gst.EnsureLoaded()) {
      fl_method_call_respond_error(
          method_call, "UNAVAILABLE",
          "GStreamer runtime libraries not found on this Linux system", nullptr,
          &resp_err);
      return;
    }
    FlValue* uri_val = args ? fl_value_lookup_string(args, "uri") : nullptr;
    FlValue* auto_val =
        args ? fl_value_lookup_string(args, "autoPlay") : nullptr;
    if (!uri_val || fl_value_get_type(uri_val) != FL_VALUE_TYPE_STRING) {
      fl_method_call_respond_error(method_call, "INVALID_ARGS", "Missing uri",
                                   nullptr, &resp_err);
      return;
    }
    std::string uri_str = fl_value_get_string(uri_val);
    if (uri_str.rfind("http://", 0) != 0 && uri_str.rfind("https://", 0) != 0 &&
        uri_str.rfind("file://", 0) != 0) {
      g_autofree gchar* file_uri =
          g_filename_to_uri(uri_str.c_str(), nullptr, nullptr);
      if (file_uri) uri_str = file_uri;
    }
    bool auto_play =
        !(auto_val && fl_value_get_type(auto_val) == FL_VALUE_TYPE_BOOL &&
          !fl_value_get_bool(auto_val));

    void* playbin = bridge->gst.element_factory_make("playbin", nullptr);
    g_autoptr(GError) bin_err = nullptr;
    void* video_bin = bridge->gst.parse_bin_from_description(
        "videoconvert ! video/x-raw,format=RGBA ! appsink name=uc_sink "
        "sync=true drop=true max-buffers=2",
        TRUE, &bin_err);
    if (!playbin || !video_bin) {
      if (playbin) g_object_unref(playbin);
      if (video_bin) g_object_unref(video_bin);
      fl_method_call_respond_error(
          method_call, "UNAVAILABLE",
          bin_err ? bin_err->message : "GStreamer playbin/appsink unavailable",
          nullptr, &resp_err);
      return;
    }
    void* appsink = bridge->gst.bin_get_by_name(video_bin, "uc_sink");
    g_object_set(playbin, "uri", uri_str.c_str(), "video-sink", video_bin,
                 nullptr);

    auto player = std::make_unique<LinuxVideoPlayer>();
    player->id = bridge->next_player_id++;
    player->playbin = playbin;
    player->appsink = appsink;
    player->playing = auto_play;
    player->texture = quick_peek_video_texture_new();

    fl_texture_registrar_register_texture(bridge->texture_registrar,
                                          FL_TEXTURE(player->texture));
    player->texture_id = fl_texture_get_id(FL_TEXTURE(player->texture));

    bridge->gst.element_set_state(
        playbin, auto_play ? kGstStatePlaying : kGstStatePaused);

    const int pid = player->id;
    const int64_t tid = player->texture_id;
    player->frame_timer_id =
        g_timeout_add(16, OnVideoFrameTick, new TimerCtx{bridge, pid});
    player->status_timer_id =
        g_timeout_add(250, OnVideoStatusTick, new TimerCtx{bridge, pid});

    bridge->players[pid] = std::move(player);

    g_autoptr(FlValue) out = fl_value_new_map();
    fl_value_set_string_take(out, "playerId", fl_value_new_int(pid));
    fl_value_set_string_take(out, "textureId", fl_value_new_int(tid));
    fl_method_call_respond_success(method_call, out, &resp_err);
    return;
  }

  FlValue* id_val = args ? fl_value_lookup_string(args, "playerId") : nullptr;
  int pid = (id_val && fl_value_get_type(id_val) == FL_VALUE_TYPE_INT)
                ? static_cast<int>(fl_value_get_int(id_val))
                : -1;

  if (g_strcmp0(method, "dispose") == 0) {
    DisposeLinuxVideoPlayer(bridge, pid);
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }

  auto it = bridge->players.find(pid);
  if (it == bridge->players.end()) {
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }
  auto* player = it->second.get();

  if (g_strcmp0(method, "play") == 0) {
    player->playing = true;
    bridge->gst.element_set_state(player->playbin, kGstStatePlaying);
    EmitVideoEvent(bridge, player, "playing");
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }
  if (g_strcmp0(method, "pause") == 0) {
    player->playing = false;
    bridge->gst.element_set_state(player->playbin, kGstStatePaused);
    EmitVideoEvent(bridge, player, "paused");
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }
  if (g_strcmp0(method, "seekTo") == 0) {
    FlValue* pos_val =
        args ? fl_value_lookup_string(args, "positionMs") : nullptr;
    int64_t pos_ms =
        (pos_val && fl_value_get_type(pos_val) == FL_VALUE_TYPE_INT)
            ? std::max<int64_t>(0, fl_value_get_int(pos_val))
            : 0;
    bridge->gst.element_seek(
        player->playbin, player->rate, kGstFormatTime,
        kGstSeekFlagFlush | kGstSeekFlagAccurate, kGstSeekTypeSet,
        pos_ms * kGstNsecondPerMsecond, kGstSeekTypeNone, -1);
    EmitVideoEvent(bridge, player, player->playing ? "playing" : "paused");
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }
  if (g_strcmp0(method, "setVolume") == 0) {
    FlValue* vol_val = args ? fl_value_lookup_string(args, "volume") : nullptr;
    double vol = (vol_val && fl_value_get_type(vol_val) == FL_VALUE_TYPE_FLOAT)
                     ? std::max(0.0, std::min(1.0, fl_value_get_float(vol_val)))
                     : 1.0;
    g_object_set(player->playbin, "volume", vol, nullptr);
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }
  if (g_strcmp0(method, "setPlaybackSpeed") == 0) {
    FlValue* spd_val = args ? fl_value_lookup_string(args, "speed") : nullptr;
    double spd =
        (spd_val && fl_value_get_type(spd_val) == FL_VALUE_TYPE_FLOAT)
            ? std::max(0.25, std::min(4.0, fl_value_get_float(spd_val)))
            : 1.0;
    player->rate = spd;
    int64_t pos_ns = 0;
    bridge->gst.element_query_position(player->playbin, kGstFormatTime,
                                       &pos_ns);
    bridge->gst.element_seek(player->playbin, spd, kGstFormatTime,
                             kGstSeekFlagFlush | kGstSeekFlagAccurate,
                             kGstSeekTypeSet, pos_ns, kGstSeekTypeNone, -1);
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }
  if (g_strcmp0(method, "setLooping") == 0) {
    FlValue* loop_val =
        args ? fl_value_lookup_string(args, "looping") : nullptr;
    player->looping =
        loop_val && fl_value_get_type(loop_val) == FL_VALUE_TYPE_BOOL &&
        fl_value_get_bool(loop_val);
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }

  fl_method_call_respond_not_implemented(method_call, &resp_err);
}

FlMethodErrorResponse* OnVideoEventsListen(FlEventChannel*,
                                           FlValue*,
                                           gpointer user_data) {
  auto* bridge = static_cast<QuickPeekLinuxBridge*>(user_data);
  bridge->video_events_listening = true;
  return nullptr;
}

FlMethodErrorResponse* OnVideoEventsCancel(FlEventChannel*,
                                           FlValue*,
                                           gpointer user_data) {
  auto* bridge = static_cast<QuickPeekLinuxBridge*>(user_data);
  bridge->video_events_listening = false;
  return nullptr;
}

}  // namespace

QuickPeekLinuxBridge* quick_peek_linux_register(FlEngine* engine) {
  auto* bridge = new QuickPeekLinuxBridge();
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  bridge->texture_registrar = fl_engine_get_texture_registrar(engine);

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();

  bridge->pdf_channel =
      fl_method_channel_new(messenger, kPdfChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      bridge->pdf_channel, HandlePdfMethodCall, bridge, nullptr);

  bridge->video_method_channel = fl_method_channel_new(
      messenger, kVideoMethodChannelName, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      bridge->video_method_channel, HandleVideoMethodCall, bridge, nullptr);

  bridge->video_event_channel = fl_event_channel_new(
      messenger, kVideoEventChannelName, FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(bridge->video_event_channel,
                                       OnVideoEventsListen, OnVideoEventsCancel,
                                       bridge, nullptr);

  return bridge;
}

void quick_peek_linux_dispose(QuickPeekLinuxBridge* bridge) {
  if (!bridge) return;
  bridge->video_events_listening = false;
  std::vector<int> ids;
  for (const auto& kv : bridge->players) {
    ids.push_back(kv.first);
  }
  for (int id : ids) {
    DisposeLinuxVideoPlayer(bridge, id);
  }
  for (auto& kv : bridge->pdf_docs) {
    if (kv.second) g_object_unref(kv.second);
  }
  bridge->pdf_docs.clear();

  if (bridge->pdf_channel) {
    fl_method_channel_set_method_call_handler(bridge->pdf_channel, nullptr,
                                              nullptr, nullptr);
    g_clear_object(&bridge->pdf_channel);
  }
  if (bridge->video_method_channel) {
    fl_method_channel_set_method_call_handler(bridge->video_method_channel,
                                              nullptr, nullptr, nullptr);
    g_clear_object(&bridge->video_method_channel);
  }
  if (bridge->video_event_channel) {
    fl_event_channel_set_stream_handlers(bridge->video_event_channel, nullptr,
                                         nullptr, nullptr, nullptr);
    g_clear_object(&bridge->video_event_channel);
  }
  if (bridge->poppler.handle) dlclose(bridge->poppler.handle);
  if (bridge->gst.app_handle) dlclose(bridge->gst.app_handle);
  if (bridge->gst.gst_handle) dlclose(bridge->gst.gst_handle);
  delete bridge;
}
