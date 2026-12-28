package io.flutter.plugins.videoplayer;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertSame;

import android.app.UiModeManager;
import android.content.Context;
import android.content.res.Configuration;
import androidx.media3.exoplayer.upstream.DefaultBandwidthMeter;
import androidx.test.core.app.ApplicationProvider;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.Shadows;

@RunWith(RobolectricTestRunner.class)
public final class AiroBandwidthMeterTest {
  private final Context context = ApplicationProvider.getApplicationContext();

  private void setUiMode(int modeType) {
    UiModeManager manager = (UiModeManager) context.getSystemService(Context.UI_MODE_SERVICE);
    Shadows.shadowOf(manager).setCurrentModeType(modeType);
  }

  @Test
  public void televisionStartsWithAnHdEstimateSharedAcrossPlayers() {
    setUiMode(Configuration.UI_MODE_TYPE_TELEVISION);

    assertEquals(
        AiroBandwidthMeter.TV_INITIAL_BITRATE_ESTIMATE,
        AiroBandwidthMeter.get(context).getBitrateEstimate());
    assertSame(AiroBandwidthMeter.get(context), AiroBandwidthMeter.get(context));
  }

  @Test
  public void otherDevicesKeepTheStockMeter() {
    setUiMode(Configuration.UI_MODE_TYPE_NORMAL);

    assertSame(
        DefaultBandwidthMeter.getSingletonInstance(context), AiroBandwidthMeter.get(context));
  }
}
