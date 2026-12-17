#include "quick_peek_linux.h"

#include <dlfcn.h>
#include <glib.h>

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {

constexpr char kVideoMethodChannelName[] =
    "dev.leonardobani.unifycloud/quick_peek_video";
constexpr char kVideoEventChannelName[] =
    "dev.leonardobani.unifycloud/quick_peek_video_events";
constexpr int kMaxVideoDimension = 8192;

void* DlOpenNoDelete(const char* primary, const char* fallback) {
  // Never unload GStreamer/GLib modules at runtime: GStreamer registers static
  // GTypes with GLib's process-wide type system.
  const int flags = RTLD_LAZY | RTLD_NODELETE;
  void* h = dlopen(primary, flags);
  if (!h && fallback != nullptr) {
    h = dlopen(fallback, flags);
  }
  return h;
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
    gst_handle = DlOpenNoDelete("libgstreamer-1.0.so.0", "libgstreamer-1.0.so");
    app_handle = DlOpenNoDelete("libgstapp-1.0.so.0", "libgstapp-1.0.so");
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
// Pre-seeded with a 1x1 opaque black RGBA pixel so Impeller/GLES never sees
// an empty 0x0 buffer on frame 0; freed strictly in GObject::finalize after
// Flutter's render thread drops its last reference.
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

static void quick_peek_video_texture_finalize(GObject* object) {
  auto* self = QUICK_PEEK_VIDEO_TEXTURE(object);
  delete self->front_buffer;
  self->front_buffer = nullptr;
  delete self->back_buffer;
  self->back_buffer = nullptr;
  delete self->mutex;
  self->mutex = nullptr;
  G_OBJECT_CLASS(quick_peek_video_texture_parent_class)->finalize(object);
}

static void quick_peek_video_texture_class_init(
    QuickPeekVideoTextureClass* klass) {
  FL_PIXEL_BUFFER_TEXTURE_CLASS(klass)->copy_pixels =
      quick_peek_video_texture_copy_pixels;
  G_OBJECT_CLASS(klass)->finalize = quick_peek_video_texture_finalize;
}

static void quick_peek_video_texture_init(QuickPeekVideoTexture* self) {
  self->mutex = new std::mutex();
  self->front_buffer = new std::vector<uint8_t>({0, 0, 0, 255});
  self->back_buffer = new std::vector<uint8_t>();
  self->front_width = 1;
  self->front_height = 1;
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
  FlMethodChannel* video_method_channel = nullptr;
  FlEventChannel* video_event_channel = nullptr;
  bool video_events_listening = false;
  guint replay_idle_id = 0;

  GstApi gst;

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
        bridge->gst.structure_get_int(st, "height", &h) && w > 0 && h > 0 &&
        w <= kMaxVideoDimension && h <= kMaxVideoDimension) {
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

void StartFrameTimer(QuickPeekLinuxBridge* bridge, LinuxVideoPlayer* player);
void StopFrameTimer(LinuxVideoPlayer* player);
void StopStatusTimer(LinuxVideoPlayer* player);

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
    StopFrameTimer(player);
    StopStatusTimer(player);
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
      StartFrameTimer(bridge, player);
      EmitVideoEvent(bridge, player, "playing");
    } else {
      player->playing = false;
      StopFrameTimer(player);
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
    if (!player->playing) {
      StopFrameTimer(player);
    }
  }
}

struct TimerCtx {
  QuickPeekLinuxBridge* bridge;
  int player_id;
};

void DeleteTimerCtx(gpointer user_data) {
  delete static_cast<TimerCtx*>(user_data);
}

gboolean OnVideoFrameTick(gpointer user_data);

void StartFrameTimer(QuickPeekLinuxBridge* bridge, LinuxVideoPlayer* player) {
  if (!player || player->failed || player->frame_timer_id != 0) return;
  player->frame_timer_id = g_timeout_add_full(
      G_PRIORITY_DEFAULT, 16, OnVideoFrameTick,
      new TimerCtx{bridge, player->id}, DeleteTimerCtx);
}

void StopFrameTimer(LinuxVideoPlayer* player) {
  if (!player || player->frame_timer_id == 0) return;
  const guint id = player->frame_timer_id;
  player->frame_timer_id = 0;
  g_source_remove(id);
}

void StopStatusTimer(LinuxVideoPlayer* player) {
  if (!player || player->status_timer_id == 0) return;
  const guint id = player->status_timer_id;
  player->status_timer_id = 0;
  g_source_remove(id);
}

gboolean OnVideoFrameTick(gpointer user_data) {
  auto* ctx = static_cast<TimerCtx*>(user_data);
  auto it = ctx->bridge->players.find(ctx->player_id);
  if (it == ctx->bridge->players.end()) {
    return G_SOURCE_REMOVE;
  }
  auto* player = it->second.get();
  if (!player->appsink || !ctx->bridge->gst.available || player->failed) {
    player->frame_timer_id = 0;
    return G_SOURCE_REMOVE;
  }

  PollGStreamerBus(ctx->bridge, player);
  if (player->failed || (!player->playing && player->ready_emitted)) {
    player->frame_timer_id = 0;
    return G_SOURCE_REMOVE;
  }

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
    return G_SOURCE_REMOVE;
  }
  auto* player = it->second.get();
  if (player->failed) {
    player->status_timer_id = 0;
    return G_SOURCE_REMOVE;
  }
  PollGStreamerBus(ctx->bridge, player);
  if (player->failed) {
    player->status_timer_id = 0;
    return G_SOURCE_REMOVE;
  }
  if (player->playing && !player->buffering && player->ready_emitted) {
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
    // Constrain to SystemMemory so VA-API/DMABuf decoders never pass non-CPU-
    // mappable GPU surfaces into gst_buffer_map().
    void* video_bin = bridge->gst.parse_bin_from_description(
        "videoconvert ! video/x-raw(memory:SystemMemory),format=RGBA ! "
        "appsink name=uc_sink sync=true drop=true max-buffers=2",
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
    fl_texture_registrar_mark_texture_frame_available(
        bridge->texture_registrar, FL_TEXTURE(player->texture));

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
    StartFrameTimer(bridge, player.get());
    player->status_timer_id = g_timeout_add_full(
        G_PRIORITY_DEFAULT, 250, OnVideoStatusTick, new TimerCtx{bridge, pid},
        DeleteTimerCtx);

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
    StartFrameTimer(bridge, player);
    bridge->gst.element_set_state(player->playbin, kGstStatePlaying);
    EmitVideoEvent(bridge, player, "playing");
    fl_method_call_respond_success(method_call, nullptr, &resp_err);
    return;
  }
  if (g_strcmp0(method, "pause") == 0) {
    player->playing = false;
    StopFrameTimer(player);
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
    if (player->playing) {
      StartFrameTimer(bridge, player);
    }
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

gboolean ReplayVideoEventsIdle(gpointer user_data) {
  auto* bridge = static_cast<QuickPeekLinuxBridge*>(user_data);
  bridge->replay_idle_id = 0;
  if (!bridge->video_events_listening) return G_SOURCE_REMOVE;
  for (auto& kv : bridge->players) {
    LinuxVideoPlayer* player = kv.second.get();
    if (player->failed) {
      EmitVideoEvent(bridge, player, "error", player->last_error.c_str());
    } else if (player->ready_emitted) {
      EmitVideoEvent(bridge, player, player->playing ? "playing" : "ready");
    }
  }
  return G_SOURCE_REMOVE;
}

FlMethodErrorResponse* OnVideoEventsListen(FlEventChannel*,
                                           FlValue*,
                                           gpointer user_data) {
  auto* bridge = static_cast<QuickPeekLinuxBridge*>(user_data);
  bridge->video_events_listening = true;
  if (bridge->replay_idle_id == 0 && !bridge->players.empty()) {
    bridge->replay_idle_id = g_idle_add(ReplayVideoEventsIdle, bridge);
  }
  return nullptr;
}

FlMethodErrorResponse* OnVideoEventsCancel(FlEventChannel*,
                                           FlValue*,
                                           gpointer user_data) {
  auto* bridge = static_cast<QuickPeekLinuxBridge*>(user_data);
  bridge->video_events_listening = false;
  if (bridge->replay_idle_id != 0) {
    g_source_remove(bridge->replay_idle_id);
    bridge->replay_idle_id = 0;
  }
  return nullptr;
}

}  // namespace

QuickPeekLinuxBridge* quick_peek_linux_register(FlEngine* engine) {
  auto* bridge = new QuickPeekLinuxBridge();
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  bridge->texture_registrar = fl_engine_get_texture_registrar(engine);

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();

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
  if (bridge->replay_idle_id != 0) {
    g_source_remove(bridge->replay_idle_id);
    bridge->replay_idle_id = 0;
  }
  std::vector<int> ids;
  for (const auto& kv : bridge->players) {
    ids.push_back(kv.first);
  }
  for (int id : ids) {
    DisposeLinuxVideoPlayer(bridge, id);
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
  delete bridge;
}
