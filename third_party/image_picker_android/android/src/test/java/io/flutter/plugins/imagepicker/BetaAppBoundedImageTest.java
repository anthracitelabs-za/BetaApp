package io.flutter.plugins.imagepicker;

import static org.junit.Assert.*;
import java.io.*;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.robolectric.Robolectric;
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
  // A recreated delegate has no pending Dart callback or in-memory picker state.
  private ImagePickerDelegate recreatedDelegate(Activity activity, ExecutorService executor) {
    return new ImagePickerDelegate(
        activity, new ImageResizer(activity, new ExifDataCopier()),
        null, null, null, new ImagePickerCache(activity),
        null, null, new FileUtils(), executor);
  }

  @Test
  public void recreatedDelegateRecoversSelectedImageExactlyOnce() throws Exception {
    Activity activity = Robolectric.buildActivity(Activity.class).setup().get();
    ImagePickerCache cache = new ImagePickerCache(activity);
    cache.clear();
    ExecutorService executor = Executors.newSingleThreadExecutor();
    File selected = null;
    try {
      byte[] original = android.util.Base64.decode(
          "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgYGAAAAAEAAH2FzhVAAAAAElFTkSuQmCC", android.util.Base64.DEFAULT);
      Uri uri = Uri.parse("content://fixture/recovered");
      Shadows.shadowOf(activity.getContentResolver()).registerInputStream(
          uri, new ByteArrayInputStream(original));
      ImagePickerDelegate delegate = recreatedDelegate(activity, executor);
      assertTrue(delegate.onActivityResult(ImagePickerDelegate.REQUEST_CODE_CHOOSE_IMAGE_FROM_GALLERY,
          Activity.RESULT_OK, new Intent().setData(uri)));
      // The platform background retrieval may arrive while the result is being staged.
      CacheRetrievalResult recovered = delegate.retrieveLostImage();
      assertNotNull(recovered);
      assertEquals(CacheRetrievalType.IMAGE, recovered.getType());
      assertNull(recovered.getError());
      assertEquals(1, recovered.getPaths().size());
      selected = new File(recovered.getPaths().get(0));
      assertArrayEquals(original, java.nio.file.Files.readAllBytes(selected.toPath()));
      assertEquals(activity.getCacheDir().getCanonicalFile(), selected.getCanonicalFile().getParentFile());
      assertNull(delegate.retrieveLostImage());
    } finally {
      executor.shutdownNow();
      executor.awaitTermination(5, TimeUnit.SECONDS);
      cache.clear();
      if (selected != null) selected.delete();
    }
  }

  @Test
  public void recreatedDelegateReturnsOversizedFailureExactlyOnce() throws Exception {
    Activity activity = Robolectric.buildActivity(Activity.class).setup().get();
    ImagePickerCache cache = new ImagePickerCache(activity);
    cache.clear();
    ExecutorService executor = Executors.newSingleThreadExecutor();
    try {
      Uri uri = Uri.parse("content://fixture/recovered-oversized");
      Shadows.shadowOf(activity.getContentResolver()).registerInputStream(
          uri, new ByteArrayInputStream(new byte[FileUtils.MAX_IMAGE_BYTES + 1]));
      ImagePickerDelegate delegate = recreatedDelegate(activity, executor);
      assertTrue(delegate.onActivityResult(ImagePickerDelegate.REQUEST_CODE_CHOOSE_IMAGE_FROM_GALLERY,
          Activity.RESULT_OK, new Intent().setData(uri)));
      CacheRetrievalResult recovered = delegate.retrieveLostImage();
      assertNotNull(recovered);
      assertEquals(CacheRetrievalType.IMAGE, recovered.getType());
      assertTrue(recovered.getPaths().isEmpty());
      assertNotNull(recovered.getError());
      assertEquals("image_too_large", recovered.getError().getCode());
      assertNull(delegate.retrieveLostImage());
    } finally {
      executor.shutdownNow();
      executor.awaitTermination(5, TimeUnit.SECONDS);
      cache.clear();
    }
  }

  @Test
  public void persistedTimeoutWithoutPathIsRecoveredExactlyOnce() throws Exception {
    Activity activity = Robolectric.buildActivity(Activity.class).setup().get();
    ImagePickerCache cache = new ImagePickerCache(activity);
    cache.clear();
    ExecutorService executor = Executors.newSingleThreadExecutor();
    try {
      cache.saveType(ImagePickerCache.CacheType.IMAGE);
      cache.saveResult(null, "image_provider_timeout", "The image provider did not respond.");
      ImagePickerDelegate delegate = recreatedDelegate(activity, executor);
      CacheRetrievalResult recovered = delegate.retrieveLostImage();
      assertNotNull(recovered);
      assertEquals("image_provider_timeout", recovered.getError().getCode());
      assertTrue(recovered.getPaths().isEmpty());
      assertNull(delegate.retrieveLostImage());
    } finally {
      executor.shutdownNow();
      cache.clear();
    }
  }
}
