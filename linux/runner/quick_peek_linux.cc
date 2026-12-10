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

void* DlOpenFirst(const char* primary, const char* fallback) {
  void* h = dlopen(primary, RTLD_LAZY);
  if (!h && fallback != nullptr) {
    h = dlopen(fallback, RTLD_LAZY);
  }
  return h;
}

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
    handle = DlOpenFirst("libpoppler-glib.so.8", "libpoppler-glib.so");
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
constexpr int kGstStateChangeFailure = 0;
constexpr int kGstStateNull = 1;
constexpr int kGstStatePaused = 3;
constexpr int kGstStatePlaying = 4;
constexpr int kGstFormatTime = 3;
constexpr int kGstSeekFlagFlush = 1 << 0;
constexpr int kGstSeekFlagAccurate = 1 << 1;
constexpr int kGstSeekFlagKeyUnit = 1 << 2;
constexpr int kGstSeekTypeNone = 0;
constexpr int kGstSeekTypeSet = 1;
constexpr int kGstMapRead = 1;
constexpr int kGstMessageEos = 1 << 0;
constexpr int kGstMessageError = 1 << 1;
constexpr int kGstMessageBuffering = 1 << 5;
constexpr int kGstMessageAsyncDone = 1 << 20;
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

  gboolean (*init_check)(int* argc, char*** argv, GError** err) = nullptr;
  void* (*element_factory_make)(const char* factoryname,
                                const char* name) = nullptr;
  void* (*parse_bin_from_description)(const char* bin_description,
                                      gboolean ghost_unlinked_pads,
                                      GError** err) = nullptr;
  void* (*bin_get_by_name)(void* bin, const char* name) = nullptr;
  void* (*element_get_bus)(void* element) = nullptr;
  void* (*bus_pop_filtered)(void* bus, int types) = nullptr;
  void (*message_parse_error)(void* message,
                              GError** gerror,
                              gchar** debug) = nullptr;
  void (*message_parse_buffering)(void* message, int* percent) = nullptr;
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
  void* (*app_sink_try_pull_preroll)(void* appsink, uint64_t timeout) = nullptr;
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
  void* (*object_ref_sink)(void* object) = nullptr;
  void (*object_unref)(void* object) = nullptr;

  bool EnsureLoaded() {
    if (attempted) return available;
    attempted = true;
    gst_handle = DlOpenFirst("libgstreamer-1.0.so.0", "libgstreamer-1.0.so");
    app_handle = DlOpenFirst("libgstapp-1.0.so.0", "libgstapp-1.0.so");
    if (!gst_handle || !app_handle) return false;

    init_check = reinterpret_cast<decltype(init_check)>(
        dlsym(gst_handle, "gst_init_check"));
    element_factory_make = reinterpret_cast<decltype(element_factory_make)>(
        dlsym(gst_handle, "gst_element_factory_make"));
    parse_bin_from_description =
        reinterpret_cast<decltype(parse_bin_from_description)>(
            dlsym(gst_handle, "gst_parse_bin_from_description"));
    bin_get_by_name = reinterpret_cast<decltype(bin_get_by_name)>(
        dlsym(gst_handle, "gst_bin_get_by_name"));
    element_get_bus = reinterpret_cast<decltype(element_get_bus)>(
        dlsym(gst_handle, "gst_element_get_bus"));
    bus_pop_filtered = reinterpret_cast<decltype(bus_pop_filtered)>(
        dlsym(gst_handle, "gst_bus_pop_filtered"));
    message_parse_error = reinterpret_cast<decltype(message_parse_error)>(
        dlsym(gst_handle, "gst_message_parse_error"));
    message_parse_buffering =
        reinterpret_cast<decltype(message_parse_buffering)>(
            dlsym(gst_handle, "gst_message_parse_buffering"));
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
    app_sink_try_pull_preroll =
        reinterpret_cast<decltype(app_sink_try_pull_preroll)>(
            dlsym(app_handle, "gst_app_sink_try_pull_preroll"));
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
    object_ref_sink = reinterpret_cast<decltype(object_ref_sink)>(
        dlsym(gst_handle, "gst_object_ref_sink"));
    object_unref = reinterpret_cast<decltype(object_unref)>(
        dlsym(gst_handle, "gst_object_unref"));

    const bool symbols_ok =
        init_check && element_factory_make && parse_bin_from_description &&
        bin_get_by_name && element_get_bus && bus_pop_filtered &&
        message_parse_error && message_parse_buffering && element_set_state &&
        element_query_position && element_query_duration && element_seek &&
        app_sink_try_pull_sample && sample_get_buffer && sample_get_caps &&
        caps_get_structure && structure_get_int && buffer_map && buffer_unmap &&
        mini_object_unref && object_ref_sink && object_unref;
    if (!symbols_ok) return false;

    g_autoptr(GError) init_err = nullptr;
    available = init_check(nullptr, nullptr, &init_err) == TRUE;
    if (!available && init_err) {
      g_warning("QuickPeek GStreamer init failed: %s", init_err->message);
    }
    return available;
  }
};

// ---------------------------------------------------------------------------
// Double-buffered FlPixelBufferTexture for Linux GStreamer RGBA frames.
// Main thread writes into back_buffer; Flutter render thread swaps into
// front_buffer exclusively inside copy_pixels so out_buffer stays immutable
// until the next render tick.
// ---------------------------------------------------------------------------
G_DECLARE_FINAL_TYPE(QuickPeekVideoTexture,
                     quick_peek_video_texture,
                     QUICK_PEEK,
                     VIDEO_TEXTURE,
                     FlPixelBufferTexture)

struct _QuickPeekVideoTexture {
  FlPixelBufferTexture parent_instance;
  std::mutex* mutex;
  std::vector<uint8_t>* front_buffer;
  std::vector<uint8_t>* back_buffer;
  uint32_t front_width;
  uint32_t front_height;
  uint32_t back_width;
  uint32_t back_height;
  bool has_new_frame;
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
  if (!self->mutex || !self->front_buffer || !self->back_buffer) {
    return FALSE;
  }
  {
    std::lock_guard<std::mutex> lock(*self->mutex);
    if (self->has_new_frame) {
      self->front_buffer->swap(*self->back_buffer);
      self->front_width = self->back_width;
      self->front_height = self->back_height;
      self->has_new_frame = false;
    }
  }
  if (self->front_buffer->empty() || self->front_width == 0 ||
      self->front_height == 0) {
    return FALSE;
  }
  *out_buffer = self->front_buffer->data();
  *width = self->front_width;
  *height = self->front_height;
  return TRUE;
}

static void quick_peek_video_texture_dispose(GObject* object) {
  auto* self = QUICK_PEEK_VIDEO_TEXTURE(object);
  delete self->front_buffer;
  self->front_buffer = nullptr;
  delete self->back_buffer;
  self->back_buffer = nullptr;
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
  self->front_buffer = new std::vector<uint8_t>();
  self->back_buffer = new std::vector<uint8_t>();
  self->front_width = 0;
  self->front_height = 0;
  self->back_width = 0;
  self->back_height = 0;
  self->has_new_frame = false;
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
  void* bus = nullptr;
  double rate = 1.0;
  bool playing = false;
  bool looping = false;
  bool ready_emitted = false;
  bool buffering = false;
  bool failed = false;
  int buffered_percent = 0;
  int width = 0;
  int height = 0;
  std::string last_error;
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
    if (!bridge->gst.element_query_position(player->playbin, kGstFormatTime,
                                            &pos_ns)) {
      pos_ns = 0;
    }
    if (!bridge->gst.element_query_duration(player->playbin, kGstFormatTime,
                                            &dur_ns)) {
      dur_ns = 0;
    }
  }
  const int64_t pos_ms = std::max<int64_t>(0, pos_ns / kGstNsecondPerMsecond);
  const int64_t dur_ms = std::max<int64_t>(0, dur_ns / kGstNsecondPerMsecond);
  const int64_t buf_ms =
      (player && dur_ms > 0)
          ? (dur_ms * std::max(0, std::min(100, player->buffered_percent))) /
                100
          : 0;

  g_autoptr(FlValue) ev = fl_value_new_map();
  fl_value_set_string_take(ev, "playerId",
                           fl_value_new_int(player ? player->id : -1));
  fl_value_set_string_take(ev, "state", fl_value_new_string(state_str));
  fl_value_set_string_take(ev, "positionMs", fl_value_new_int(pos_ms));
  fl_value_set_string_take(ev, "durationMs", fl_value_new_int(dur_ms));
  fl_value_set_string_take(ev, "bufferedMs", fl_value_new_int(buf_ms));
  fl_value_set_string_take(ev, "width",
                           fl_value_new_int(player ? player->width : 0));
  fl_value_set_string_take(ev, "height",
                           fl_value_new_int(player ? player->height : 0));
  if (error_msg != nullptr && error_msg[0] != '\0') {
    fl_value_set_string_take(ev, "error", fl_value_new_string(error_msg));
  }
  g_autoptr(GError) err = nullptr;
  fl_event_channel_send(bridge->video_event_channel, ev, nullptr, &err);
}

void UploadSampleToTexture(QuickPeekLinuxBridge* bridge,
                           LinuxVideoPlayer* player,
                           void* sample) {
  if (!sample || !player || !player->texture) return;
  void* buffer = bridge->gst.sample_get_buffer(sample);
  void* caps = bridge->gst.sample_get_caps(sample);
  if (buffer && caps) {
    void* st = bridge->gst.caps_get_structure(caps, 0);
    int w = 0;
    int h = 0;
    if (st && bridge->gst.structure_get_int(st, "width", &w) &&
        bridge->gst.structure_get_int(st, "height", &h) && w > 0 && h > 0) {
      GstMapInfoCompat map_info{};
      if (bridge->gst.buffer_map(buffer, &map_info, kGstMapRead)) {
        const size_t expected = static_cast<size_t>(w) * h * 4;
        if (map_info.data && map_info.size >= expected) {
          {
            std::lock_guard<std::mutex> lock(*player->texture->mutex);
            player->texture->back_buffer->assign(map_info.data,
                                                 map_info.data + expected);
            player->texture->back_width = static_cast<uint32_t>(w);
            player->texture->back_height = static_cast<uint32_t>(h);
            player->texture->has_new_frame = true;
          }
          player->width = w;
          player->height = h;
          fl_texture_registrar_mark_texture_frame_available(
              bridge->texture_registrar, FL_TEXTURE(player->texture));
          if (!player->ready_emitted) {
            player->ready_emitted = true;
            EmitVideoEvent(bridge, player,
                           player->playing ? "playing" : "ready");
          }
        }
        bridge->gst.buffer_unmap(buffer, &map_info);
      }
    }
  }
  bridge->gst.mini_object_unref(sample);
}

void PollGStreamerBus(QuickPeekLinuxBridge* bridge, LinuxVideoPlayer* player) {
  if (!bridge || !player || !player->bus || !bridge->gst.available ||
      player->failed) {
    return;
  }

  // 1. Check for fatal pipeline errors (missing codecs, broken URI, etc.)
  while (void* msg =
             bridge->gst.bus_pop_filtered(player->bus, kGstMessageError)) {
    GError* gerr = nullptr;
    gchar* dbg = nullptr;
    bridge->gst.message_parse_error(msg, &gerr, &dbg);
    std::string err_text =
        (gerr && gerr->message) ? gerr->message : "GStreamer playback error";
    if (gerr) g_error_free(gerr);
    if (dbg) g_free(dbg);
    bridge->gst.mini_object_unref(msg);

    player->failed = true;
    player->playing = false;
    player->last_error = err_text;
    bridge->gst.element_set_state(player->playbin, kGstStateNull);
    EmitVideoEvent(bridge, player, "error", err_text.c_str());
    return;
  }

  // 2. Check for End-of-Stream (loop or emit completed)
  while (void* msg =
             bridge->gst.bus_pop_filtered(player->bus, kGstMessageEos)) {
    bridge->gst.mini_object_unref(msg);
    if (player->looping) {
      bridge->gst.element_seek(
          player->playbin, player->rate, kGstFormatTime,
          kGstSeekFlagFlush | kGstSeekFlagKeyUnit, kGstSeekTypeSet, 0,
          kGstSeekTypeNone, -1);
      bridge->gst.element_set_state(player->playbin, kGstStatePlaying);
      player->playing = true;
      EmitVideoEvent(bridge, player, "playing");
    } else {
      player->playing = false;
      bridge->gst.element_set_state(player->playbin, kGstStatePaused);
      EmitVideoEvent(bridge, player, "completed");
    }
  }

  // 3. Check for network buffering progress
  while (void* msg = bridge->gst.bus_pop_filtered(player->bus,
                                                  kGstMessageBuffering)) {
    int percent = 100;
    bridge->gst.message_parse_buffering(msg, &percent);
    bridge->gst.mini_object_unref(msg);
    player->buffered_percent = std::max(0, std::min(100, percent));
    if (percent < 100) {
      player->buffering = true;
      EmitVideoEvent(bridge, player, "buffering");
    } else if (player->buffering) {
      player->buffering = false;
      EmitVideoEvent(bridge, player, player->playing ? "playing" : "paused");
    }
  }

  // 4. Check for async preroll completion (ready to play / paused seek finished)
  while (void* msg =
             bridge->gst.bus_pop_filtered(player->bus, kGstMessageAsyncDone)) {
    bridge->gst.mini_object_unref(msg);
    if (player->appsink && bridge->gst.app_sink_try_pull_preroll) {
      if (void* preroll =
              bridge->gst.app_sink_try_pull_preroll(player->appsink, 0)) {
        UploadSampleToTexture(bridge, player, preroll);
      }
    }
    if (!player->ready_emitted) {
      player->ready_emitted = true;
      EmitVideoEvent(bridge, player, player->playing ? "playing" : "ready");
    }
  }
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
  if (!player->appsink || !ctx->bridge->gst.available || player->failed) {
    return G_SOURCE_CONTINUE;
  }

  PollGStreamerBus(ctx->bridge, player);
  if (player->failed) return G_SOURCE_CONTINUE;

  // Drain to the latest queued sample so high-fps videos never fall behind.
  void* latest = nullptr;
  for (int i = 0; i < 4; ++i) {
    void* next = ctx->bridge->gst.app_sink_try_pull_sample(player->appsink, 0);
    if (!next) break;
    if (latest) ctx->bridge->gst.mini_object_unref(latest);
    latest = next;
  }
  if (!latest && !player->ready_emitted &&
      ctx->bridge->gst.app_sink_try_pull_preroll) {
    latest = ctx->bridge->gst.app_sink_try_pull_preroll(player->appsink, 0);
  }
  if (latest) {
    UploadSampleToTexture(ctx->bridge, player, latest);
  }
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
  PollGStreamerBus(ctx->bridge, player);
  if (player->playing && !player->failed && !player->buffering &&
      player->ready_emitted) {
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
  if (player->bus && bridge->gst.available) {
    bridge->gst.object_unref(player->bus);
    player->bus = nullptr;
  }
  if (player->playbin && bridge->gst.available) {
    bridge->gst.element_set_state(player->playbin, kGstStateNull);
    bridge->gst.object_unref(player->playbin);
    player->playbin = nullptr;
  }
  if (player->appsink && bridge->gst.available) {
    bridge->gst.object_unref(player->appsink);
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
        1, std::min(kMaxPdfRenderDimension,
                    static_cast<int>(std::round(pw * scale))));
    int render_h = std::max(
        1, std::min(kMaxPdfRenderDimension,
                    static_cast<int>(std::round(ph * scale))));

    cairo_surface_t* surface =
        cairo_image_surface_create(CAIRO_FORMAT_ARGB32, render_w, render_h);
    if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS) {
      cairo_surface_destroy(surface);
      g_object_unref(page);
      fl_method_call_respond_error(method_call, "RENDER_FAILED",
                                   "Failed to allocate Cairo surface", nullptr,
                                   &resp_err);
      return;
    }
    cairo_t* cr = cairo_create(surface);
    cairo_set_source_rgb(cr, 1.0, 1.0, 1.0);
    cairo_paint(cr);
    cairo_scale(cr, static_cast<double>(render_w) / std::max(1.0, pw),
                static_cast<double>(render_h) / std::max(1.0, ph));
    bridge->poppler.page_render(page, cr);
    cairo_destroy(cr);
    g_object_unref(page);

    std::vector<uint8_t> png_bytes;
    cairo_status_t png_status = cairo_surface_write_to_png_stream(
        surface, CairoWriteVector, &png_bytes);
    cairo_surface_destroy(surface);

    if (png_status != CAIRO_STATUS_SUCCESS || png_bytes.empty()) {
      fl_method_call_respond_error(method_call, "RENDER_FAILED",
                                   "Failed to encode PDF page PNG", nullptr,
                                   &resp_err);
      return;
    }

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
          "GStreamer runtime plugins (libgstapp-1.0.so.0) not found. "
          "Install gstreamer1.0-plugins-base, gstreamer1.0-plugins-good, "
          "and gstreamer1.0-libav (or use the Flatpak build).",
          nullptr, &resp_err);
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
      if (playbin) {
        bridge->gst.object_ref_sink(playbin);
        bridge->gst.object_unref(playbin);
      }
      if (video_bin) {
        bridge->gst.object_ref_sink(video_bin);
        bridge->gst.object_unref(video_bin);
      }
      fl_method_call_respond_error(
          method_call, "UNAVAILABLE",
          bin_err ? bin_err->message
                  : "GStreamer playbin/videoconvert/appsink plugin unavailable",
          nullptr, &resp_err);
      return;
    }

    bridge->gst.object_ref_sink(playbin);
    void* appsink = bridge->gst.bin_get_by_name(video_bin, "uc_sink");
    if (!appsink) {
      bridge->gst.object_ref_sink(video_bin);
      bridge->gst.object_unref(video_bin);
      bridge->gst.object_unref(playbin);
      fl_method_call_respond_error(
          method_call, "UNAVAILABLE",
          "GStreamer appsink element could not be located", nullptr, &resp_err);
      return;
    }
    g_object_set(playbin, "uri", uri_str.c_str(), "video-sink", video_bin,
                 nullptr);

    void* bus = bridge->gst.element_get_bus(playbin);

    auto player = std::make_unique<LinuxVideoPlayer>();
    player->id = bridge->next_player_id++;
    player->playbin = playbin;
    player->appsink = appsink;
    player->bus = bus;
    player->playing = auto_play;
    player->texture = quick_peek_video_texture_new();

    fl_texture_registrar_register_texture(bridge->texture_registrar,
                                          FL_TEXTURE(player->texture));
    player->texture_id = fl_texture_get_id(FL_TEXTURE(player->texture));

    const int state_ret = bridge->gst.element_set_state(
        playbin, auto_play ? kGstStatePlaying : kGstStatePaused);
    if (state_ret == kGstStateChangeFailure) {
      std::string err_msg = "Failed to start GStreamer video pipeline";
      if (bus) {
        if (void* msg = bridge->gst.bus_pop_filtered(bus, kGstMessageError)) {
          GError* gerr = nullptr;
          gchar* dbg = nullptr;
          bridge->gst.message_parse_error(msg, &gerr, &dbg);
          if (gerr && gerr->message) err_msg = gerr->message;
          if (gerr) g_error_free(gerr);
          if (dbg) g_free(dbg);
          bridge->gst.mini_object_unref(msg);
        }
      }
      bridge->gst.element_set_state(playbin, kGstStateNull);
      if (bus) bridge->gst.object_unref(bus);
      bridge->gst.object_unref(playbin);
      bridge->gst.object_unref(appsink);
      fl_texture_registrar_unregister_texture(bridge->texture_registrar,
                                              FL_TEXTURE(player->texture));
      g_object_unref(player->texture);
      fl_method_call_respond_error(method_call, "CREATE_FAILED",
                                   err_msg.c_str(), nullptr, &resp_err);
      return;
    }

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
        kGstSeekFlagFlush | kGstSeekFlagKeyUnit, kGstSeekTypeSet,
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
  // Replay current state of any already-ready or failed players so early events
  // before the EventChannel handshake are never lost.
  for (auto& kv : bridge->players) {
    LinuxVideoPlayer* player = kv.second.get();
    if (player->failed) {
      EmitVideoEvent(bridge, player, "error", player->last_error.c_str());
    } else if (player->ready_emitted) {
      EmitVideoEvent(bridge, player, player->playing ? "playing" : "ready");
    }
  }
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
