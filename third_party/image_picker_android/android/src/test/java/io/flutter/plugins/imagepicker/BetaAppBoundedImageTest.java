package io.flutter.plugins.imagepicker;

import static org.junit.Assert.*;
import java.io.*;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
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
  @Test
  public void blockedOpenTimesOutAndLateReturnDoesNotCreateFile() throws Exception {
    Context context = ApplicationProvider.getApplicationContext();
    File directory = context.getCacheDir();
    String[] before = directory.list();
    assertNotNull(before);
    java.util.Arrays.sort(before);
    CountDownLatch release = new CountDownLatch(1);
    CountDownLatch closed = new CountDownLatch(1);
    try {
      try {
        FileUtils.copyImageWithDeadline(directory, () -> {
          // A hostile provider can ignore cancellation/interruption.
          while (release.getCount() != 0) {
            try { release.await(); } catch (InterruptedException ignored) { }
          }
          return new ByteArrayInputStream(new byte[] {1, 2, 3}) {
            @Override public void close() { closed.countDown(); }
          };
        }, 1000);
        fail("Expected provider deadline");
      } catch (FileUtils.ProviderTimeoutException expected) {
        assertEquals("Image provider timed out.", expected.getMessage());
      }
    } finally {
      release.countDown();
    }
    assertTrue(closed.await(5, TimeUnit.SECONDS));
    String[] after = directory.list();
    assertNotNull(after);
    java.util.Arrays.sort(after);
    assertArrayEquals(before, after);
  }

  @Test
  public void stalledReadTimesOutAndDeletesPartialFile() throws Exception {
    Context context = ApplicationProvider.getApplicationContext();
    File directory = context.getCacheDir();
    String[] before = directory.list();
    assertNotNull(before);
    java.util.Arrays.sort(before);
    CountDownLatch release = new CountDownLatch(1);
    CountDownLatch finishedRead = new CountDownLatch(1);
    try {
      try {
        FileUtils.copyImageWithDeadline(directory, () -> new InputStream() {
          private boolean first = true;
          @Override public int read() { return -1; }
          @Override public int read(byte[] bytes, int offset, int length) {
            if (first) {
              first = false;
              bytes[offset] = 1;
              return 1;
            }
            while (release.getCount() != 0) {
              try { release.await(); } catch (InterruptedException ignored) { }
            }
            finishedRead.countDown();
            return -1;
          }
        }, 1000);
        fail("Expected provider deadline");
      } catch (FileUtils.ProviderTimeoutException expected) {
        String[] after = directory.list();
        assertNotNull(after);
        java.util.Arrays.sort(after);
        assertArrayEquals(before, after);
      }
    } finally {
      release.countDown();
    }
    assertTrue(finishedRead.await(5, TimeUnit.SECONDS));

    // A late provider must not own the result of a later picker request.
    String path = FileUtils.copyImageWithDeadline(directory,
        () -> new ByteArrayInputStream(new byte[] {4, 5}), 5000);
    try {
      assertEquals(2, new File(path).length());
    } finally {
      assertTrue(new File(path).delete());
    }
  }
}
