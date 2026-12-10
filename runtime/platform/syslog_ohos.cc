// Copyright (c) 2012, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

#include "platform/globals.h"
#if defined(DART_HOST_OS_OHOS)

#include "platform/syslog.h"

#include <hilog/log.h>    // NOLINT
#include <stdio.h>        // NOLINT
#include <stdlib.h>       // NOLINT

namespace dart {
#define HILOG_LOG_DOMAIN 0x0000
#define HILOG_LOG_TAG "Dart"

static void HiLogVPrint(LogLevel level, const char* format, va_list args) {
  va_list measure_args;
  va_copy(measure_args, args);
  int len = vsnprintf(nullptr, 0, format, measure_args);
  va_end(measure_args);
  if (len < 0) return;

  char* buffer = reinterpret_cast<char*>(malloc(len + 1));
  if (buffer == nullptr) return;
  vsnprintf(buffer, len + 1, format, args);
  ((void)OH_LOG_Print(LOG_APP, level, HILOG_LOG_DOMAIN, HILOG_LOG_TAG,
                      "%{public}s", buffer));
  free(buffer);
}

void Syslog::VPrint(const char* format, va_list args) {
  va_list stdio_args;
  va_copy(stdio_args, args);
  vprintf(format, stdio_args);
  fflush(stdout);
  va_end(stdio_args);

  va_list log_args;
  va_copy(log_args, args);
  HiLogVPrint(LOG_INFO, format, log_args);
  va_end(log_args);
}

void Syslog::VPrintErr(const char* format, va_list args) {
  va_list stdio_args;
  va_copy(stdio_args, args);
  vfprintf(stderr, format, stdio_args);
  fflush(stderr);
  va_end(stdio_args);

  va_list log_args;
  va_copy(log_args, args);
  HiLogVPrint(LOG_ERROR, format, log_args);
  va_end(log_args);
}

}  // namespace dart
#endif  // defined(DART_HOST_OS_OHOS)
