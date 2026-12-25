// Airo fork hook: start televisions on an HD rendition.
package io.flutter.plugins.videoplayer;

import android.app.UiModeManager;
import android.content.Context;
import android.content.res.Configuration;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.annotation.VisibleForTesting;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.upstream.BandwidthMeter;
import androidx.media3.exoplayer.upstream.DefaultBandwidthMeter;

/**
 * Supplies the bandwidth meter that adaptive track selection reads.
 *
 * <p>Before anything has been downloaded, ExoPlayer guesses bandwidth from the country and network
 * type. On a Fire TV Stick that guess opened a 1080p channel at 960x540 and held it for several
 * seconds. Televisions get a higher first guess instead. Only the starting point changes: measured
 * throughput replaces it as soon as segments arrive, so a slow connection still steps down.
 */
@UnstableApi
public final class AiroBandwidthMeter {
  /**
   * Track selection spends at most 70% of the estimate, so this admits renditions up to 7 Mbps:
   * enough for typical 1080p, not for 4K.
   */
  @VisibleForTesting static final long TV_INITIAL_BITRATE_ESTIMATE = 10_000_000L;

  @Nullable private static DefaultBandwidthMeter tvMeter;

  private AiroBandwidthMeter() {}

  /** Returns a process-wide meter, so what one channel measured carries over to the next. */
  @NonNull
  public static synchronized BandwidthMeter get(@NonNull Context context) {
    if (!isTelevision(context)) {
      return DefaultBandwidthMeter.getSingletonInstance(context);
    }
    if (tvMeter == null) {
      tvMeter =
          new DefaultBandwidthMeter.Builder(context.getApplicationContext())
              .setInitialBitrateEstimate(TV_INITIAL_BITRATE_ESTIMATE)
              .build();
    }
    return tvMeter;
  }

  private static boolean isTelevision(@NonNull Context context) {
    UiModeManager uiMode = (UiModeManager) context.getSystemService(Context.UI_MODE_SERVICE);
    return uiMode != null
        && uiMode.getCurrentModeType() == Configuration.UI_MODE_TYPE_TELEVISION;
  }
}
