// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/*
 * Copyright (C) 2007-2008 OpenIntents.org
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 *
 * This file was modified by the Flutter authors from the following original file:
 * https://raw.githubusercontent.com/iPaulPro/aFileChooser/master/aFileChooser/src/com/ipaulpro/afilechooser/utils/FileUtils.java
 */

package io.flutter.plugins.imagepicker;

import android.content.ContentResolver;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.provider.MediaStore;
import android.webkit.MimeTypeMap;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import io.flutter.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.UUID;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

class FileUtils {
  /**
   * Copies the file from the given content URI to a temporary directory, retaining the original
   * file name if possible.
   *
   * <p>If the filename contains path indirection or separators (.. or /), the end file name will be
   * the segment after the final separator, with indirection replaced by underscores. E.g.
   * "example/../..file.png" -> "_file.png". See: <a
   * href="https://developer.android.com/privacy-and-security/risks/untrustworthy-contentprovider-provided-filename">Improperly
   * trusting ContentProvider-provided filename</a>.
   *
   * <p>Each file is placed in its own directory to avoid conflicts according to the following
   * scheme: {cacheDir}/{randomUuid}/{fileName}
   *
   * <p>File extension is changed to match MIME type of the file, if known. Otherwise, the extension
   * is left unchanged.
   *
   * <p>If the original file name is unknown, a predefined "image_picker" filename is used and the
   * file extension is deduced from the mime type (with fallback to ".jpg" in case of failure).
   */
  // BetaApp: bound the first app-owned copy of a gallery image.
  static final int MAX_IMAGE_BYTES = 10 * 1024 * 1024;

  static final class ImageTooLargeException extends IOException {
    ImageTooLargeException() {
      super("Selected image exceeds the byte limit.");
    }
  }

  static final class ProviderTimeoutException extends IOException {
    ProviderTimeoutException() {
      super("Image provider timed out.");
    }
  }

  // Process-wide and bounded even when a provider ignores interruption.
  private static ThreadPoolExecutor boundedExecutor(String name) {
    ThreadPoolExecutor executor = new ThreadPoolExecutor(
        2, 2, 30, TimeUnit.SECONDS, new ArrayBlockingQueue<>(2),
        runnable -> {
          Thread thread = new Thread(runnable, name);
          thread.setDaemon(true);
          return thread;
        },
        new ThreadPoolExecutor.AbortPolicy());
    executor.allowCoreThreadTimeOut(true);
    return executor;
  }

  private static final ThreadPoolExecutor IMAGE_READS = boundedExecutor("scanner-gallery-read");
  private static final ThreadPoolExecutor IMAGE_CLOSES = boundedExecutor("scanner-gallery-close");

  @FunctionalInterface
  interface ImageSource {
    InputStream open() throws IOException;
  }

  String getBoundedImagePathFromUri(final Context context, final Uri uri) throws IOException {
    if (!ContentResolver.SCHEME_CONTENT.equals(uri.getScheme())) {
      throw new IOException("Unsupported image source.");
    }
    return copyImageWithDeadline(
        context.getCacheDir(), () -> context.getContentResolver().openInputStream(uri), 15000);
  }

  static String copyImageWithDeadline(File directory, ImageSource source, long timeoutMillis)
      throws IOException {
    AtomicBoolean abandoned = new AtomicBoolean();
    AtomicReference<InputStream> active = new AtomicReference<>();
    AtomicReference<File> destination = new AtomicReference<>();
    // Only local file creation/open and unlink hold this lock, never provider I/O.
    Object fileLock = new Object();
    FutureTask<String> task = new FutureTask<>(() -> {
      boolean complete = false;
      try {
        try (InputStream input = source.open()) {
          if (input == null) throw new IOException("Image is unavailable.");
          active.set(input);
          FileOutputStream output;
          synchronized (fileLock) {
            if (abandoned.get()) throw new ProviderTimeoutException();
            File staged = File.createTempFile("gallery-", ".img", directory);
            destination.set(staged);
            output = new FileOutputStream(staged);
          }
          try (FileOutputStream stream = output) {
            copyBoundedImage(input, stream, abandoned);
          }
        }
        if (abandoned.get()) throw new ProviderTimeoutException();
        complete = true;
        return destination.get().getAbsolutePath();
      } finally {
        active.set(null);
        File staged = destination.get();
        if ((!complete || abandoned.get()) && staged != null) staged.delete();
      }
    });

    try {
      IMAGE_READS.execute(task);
    } catch (RejectedExecutionException rejected) {
      throw new ProviderTimeoutException();
    }

    try {
      return task.get(timeoutMillis, TimeUnit.MILLISECONDS);
    } catch (TimeoutException | InterruptedException deadline) {
      synchronized (fileLock) {
        abandoned.set(true);
        File staged = destination.get();
        if (staged != null) staged.delete();
      }
      task.cancel(true);
      IMAGE_READS.remove(task);
      InputStream input = active.get();
      if (input != null) {
        try {
          IMAGE_CLOSES.execute(() -> {
            try { input.close(); } catch (IOException | RuntimeException ignored) { }
          });
        } catch (RejectedExecutionException ignored) {
          // Cancellation remains best effort; never block the picker result.
        }
      }
      if (deadline instanceof InterruptedException) Thread.currentThread().interrupt();
      throw new ProviderTimeoutException();
    } catch (ExecutionException failure) {
      Throwable cause = failure.getCause();
      if (cause instanceof IOException) throw (IOException) cause;
      if (cause instanceof SecurityException) throw (SecurityException) cause;
      throw new IOException("Cannot read selected image.");
    }
  }

  static void copyBoundedImage(InputStream input, OutputStream output) throws IOException {
    copyBoundedImage(input, output, new AtomicBoolean());
  }

  private static void copyBoundedImage(
      InputStream input, OutputStream output, AtomicBoolean abandoned) throws IOException {
    final byte[] buffer = new byte[8192];
    int total = 0;
    while (true) {
      if (abandoned.get()) throw new ProviderTimeoutException();
      int count = input.read(buffer, 0, Math.min(buffer.length, MAX_IMAGE_BYTES - total + 1));
      if (abandoned.get()) throw new ProviderTimeoutException();
      if (count == -1) break;
      if (count == 0) throw new IOException("Invalid image stream.");
      total += count;
      if (total > MAX_IMAGE_BYTES) throw new ImageTooLargeException();
      output.write(buffer, 0, count);
    }
    if (total == 0) throw new IOException("Empty image.");
    output.flush();
  }

  String getPathFromUri(final Context context, final Uri uri) {
    try (InputStream inputStream = context.getContentResolver().openInputStream(uri)) {
      if (inputStream == null) {
        // `ContentResolver#openInputStream()` returns null when the provider cannot serve the
        // item (for example after the provider crashed, or for a cloud-only photo it could not
        // fetch). Treat it like any other unreadable item: no path, so the caller reports
        // `missing_valid_image_uri` instead of crashing on the null stream.
        return null;
      }
      String uuid = UUID.randomUUID().toString();
      File targetDirectory = new File(context.getCacheDir(), uuid);
      targetDirectory.mkdir();
      // TODO(SynSzakala) according to the docs, `deleteOnExit` does not work reliably on Android;
      // we should preferably just clear the picked files after the app startup.
      targetDirectory.deleteOnExit();
      String fileName = getImageName(context, uri);
      String extension = getImageExtension(context, uri);

      if (fileName == null) {
        Log.w("FileUtils", "Cannot get selected file name.");
        if (extension == null) extension = ".jpg";
        fileName = "image_picker" + extension;
      } else if (extension != null) {
        fileName = getBaseName(fileName) + extension;
      }
      String filePath = new File(targetDirectory, fileName).getPath();
      File outputFile = saferOpenFile(filePath, targetDirectory.getCanonicalPath());
      try (OutputStream outputStream = new FileOutputStream(outputFile)) {
        copy(inputStream, outputStream);
        return outputFile.getPath();
      }
    } catch (IOException e) {
      // If closing the output stream fails, we cannot be sure that the
      // target file was written in full. Flushing the stream merely moves
      // the bytes into the OS, not necessarily to the file.
      return null;
    } catch (SecurityException e) {
      // Calling `ContentResolver#openInputStream()` has been reported to throw a
      // `SecurityException` on some devices in certain circumstances. Instead of crashing, we
      // return `null`.
      //
      // See https://github.com/flutter/flutter/issues/100025 for more details.
      return null;
    } catch (IllegalArgumentException e) {
      // This is likely a result of an IllegalArgumentException that we have thrown in
      // saferOpenFile(). TODO(gmackall): surface this error in dart.
      return null;
    }
  }

  /**
   * @return extension of image with dot, or null if it's empty.
   */
  private static String getImageExtension(Context context, Uri uriImage) {
    String extension;

    try {
      if (uriImage.getScheme().equals(ContentResolver.SCHEME_CONTENT)) {
        final MimeTypeMap mime = MimeTypeMap.getSingleton();
        extension = mime.getExtensionFromMimeType(context.getContentResolver().getType(uriImage));
      } else {
        extension =
            MimeTypeMap.getFileExtensionFromUrl(
                Uri.fromFile(new File(uriImage.getPath())).toString());
      }
    } catch (Exception e) {
      return null;
    }

    if (extension == null || extension.isEmpty()) {
      return null;
    }

    return "." + sanitizeFilename(extension);
  }

  // From
  // https://developer.android.com/privacy-and-security/risks/untrustworthy-contentprovider-provided-filename#sanitize-provided-filenames.
  protected static @Nullable String sanitizeFilename(@Nullable String displayName) {
    if (displayName == null) {
      return null;
    }

    String[] badCharacters = new String[] {"..", "/"};
    String[] segments = displayName.split("/");
    String fileName = segments[segments.length - 1];
    for (String suspString : badCharacters) {
      fileName = fileName.replace(suspString, "_");
    }
    return fileName;
  }

  /**
   * Use with file name sanitization and an non-guessable directory. From <a
   * href="https://developer.android.com/privacy-and-security/risks/path-traversal#path-traversal-mitigations">...</a>.
   */
  protected static @NonNull File saferOpenFile(@NonNull String path, @NonNull String expectedDir)
      throws IllegalArgumentException, IOException {
    File f = new File(path);
    String canonicalPath = f.getCanonicalPath();
    if (!canonicalPath.startsWith(expectedDir)) {
      throw new IllegalArgumentException(
          "Trying to open path outside of the expected directory. File: "
              + f.getCanonicalPath()
              + " was expected to be within directory: "
              + expectedDir
              + ".");
    }
    return f;
  }

  /**
   * @return name of the image provided by ContentResolver; this may be null.
   */
  private static String getImageName(Context context, Uri uriImage) {
    try (Cursor cursor = queryImageName(context, uriImage)) {
      if (cursor == null || !cursor.moveToFirst() || cursor.getColumnCount() < 1) return null;
      String unsanitizedImageName = cursor.getString(0);
      return sanitizeFilename(unsanitizedImageName);
    }
  }

  private static Cursor queryImageName(Context context, Uri uriImage) {
    return context
        .getContentResolver()
        .query(uriImage, new String[] {MediaStore.MediaColumns.DISPLAY_NAME}, null, null, null);
  }

  private static void copy(InputStream in, OutputStream out) throws IOException {
    final byte[] buffer = new byte[4 * 1024];
    int bytesRead;
    while ((bytesRead = in.read(buffer)) != -1) {
      out.write(buffer, 0, bytesRead);
    }
    out.flush();
  }

  private static String getBaseName(String fileName) {
    int lastDotIndex = fileName.lastIndexOf('.');
    if (lastDotIndex < 0) {
      return fileName;
    }
    // Basename is everything before the last '.'.
    return fileName.substring(0, lastDotIndex);
  }
}
