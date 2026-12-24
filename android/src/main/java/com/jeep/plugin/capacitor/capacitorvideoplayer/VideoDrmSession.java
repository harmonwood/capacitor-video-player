package com.jeep.plugin.capacitor.capacitorvideoplayer;

import androidx.media3.common.MediaItem;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.drm.DrmSessionManager;

/**
 * Plugin-owned DRM session. The host wraps drm-kit {@code WidevineSession}; this plugin
 * never imports drm-kit.
 */
@UnstableApi
public interface VideoDrmSession {
  /** Attach Widevine {@link MediaItem.DrmConfiguration} ({@code C.WIDEVINE_UUID}). */
  void applyDrm(MediaItem.Builder builder);

  DrmSessionManager getDrmSessionManager();

  void start();

  /**
   * Reports whether the player plays (buffering counts as playing), also for changes from the
   * notification, lock screen or audio focus. May repeat the same value. Forward it to drm-kit
   * {@code setPlaying}; a session without renewals ignores it.
   */
  void setPlaying(boolean playing);

  void release();
}
