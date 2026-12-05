package io.flutter.plugins.imagepicker;

import static org.junit.Assert.*;
import java.io.*;
import android.content.Context;
import android.net.Uri;
import androidx.test.core.app.ApplicationProvider;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 35)
public class BetaAppBoundedImageTest {
  @Test
  public void exactlyLimitSucceeds() throws IOException {
    ByteArrayOutputStream output = new ByteArrayOutputStream();
    FileUtils.copyBoundedImage(
        new ByteArrayInputStream(new byte[FileUtils.MAX_IMAGE_BYTES]), output);
    assertEquals(FileUtils.MAX_IMAGE_BYTES, output.size());
  }

  @Test
  public void overLimitDoesNotWritePastBudget() throws IOException {
    ByteArrayOutputStream output = new ByteArrayOutputStream();
    try {
      FileUtils.copyBoundedImage(
          new ByteArrayInputStream(new byte[FileUtils.MAX_IMAGE_BYTES + 1]), output);
      fail("Expected size rejection");
    } catch (FileUtils.ImageTooLargeException expected) {
      assertTrue(output.size() <= FileUtils.MAX_IMAGE_BYTES);
    }
  }

  @Test
  public void oversizedProviderDeletesPartialFile() throws IOException {
    Context context = ApplicationProvider.getApplicationContext();
    Uri uri = Uri.parse("content://test/oversized");
    Shadows.shadowOf(context.getContentResolver()).registerInputStream(
        uri, new ByteArrayInputStream(new byte[FileUtils.MAX_IMAGE_BYTES + 1]));
    String[] before = context.getCacheDir().list();
    try {
      new FileUtils().getBoundedImagePathFromUri(context, uri);
      fail("Expected size rejection");
    } catch (FileUtils.ImageTooLargeException expected) {
      String[] after = context.getCacheDir().list();
      assertNotNull(before);
      assertNotNull(after);
      java.util.Arrays.sort(before);
      java.util.Arrays.sort(after);
      assertArrayEquals(before, after);
    }
  }

  @Test
  public void emptyStreamRejected() throws IOException {
    try {
      FileUtils.copyBoundedImage(new ByteArrayInputStream(new byte[0]),
          new ByteArrayOutputStream());
      fail("Expected empty stream rejection");
    } catch (FileUtils.ImageTooLargeException unexpected) {
      fail("Wrong typed rejection");
    } catch (IOException expected) {
      assertEquals("Empty image.", expected.getMessage());
    }
  }
}
