// Copyright (c) 2012, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

#include "platform/globals.h"
#if defined(DART_HOST_OS_OHOS)

#include "platform/syslog.h"

#include <hilog/log.h>    // NOLINT
#include <stdio.h>        // NOLINT

namespace dart {
#define HILOG_LOG_DOMAIN 0x0000
#define HILOG_LOG_TAG "Dart"

void Syslog::VPrint(const char* format, va_list args) {

  va_list stdio_args;
  va_copy(stdio_args, args);
  vprintf(format, stdio_args);
  fflush(stdout);
  va_end(stdio_args);

  va_list log_args;
  va_copy(log_args, args);
  ((void)OH_LOG_Print(LOG_APP, LOG_INFO, HILOG_LOG_DOMAIN, \
                      HILOG_LOG_TAG, format, log_args));
  va_end(log_args);
}

void Syslog::VPrintErr(const char* format, va_list args) {
  va_list stdio_args;
  va_copy(stdio_args, args);
  vprintf(format, stdio_args);
  fflush(stdout);
  va_end(stdio_args);
  va_list log_args;
  va_copy(log_args, args);
  ((void)OH_LOG_Print(LOG_APP, LOG_ERROR, HILOG_LOG_DOMAIN, \
                      HILOG_LOG_TAG, format, log_args));
  va_end(log_args);
}

}  // namespace dart
#endif  // defined(DART_HOST_OS_OHOS)
