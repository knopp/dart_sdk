/*
* Copyright 2021-2024 Huawei Device Co., Ltd. All rights reserved.
* Use of this source code is governed by a BSD-style license that
* can be found in the LICENSE file.
*/

#ifndef RUNTIME_PLATFORM_HWADDRESS_SANITIZER_H_
#define RUNTIME_PLATFORM_HWADDRESS_SANITIZER_H_

#include <sanitizer/hwasan_interface.h>
#include "platform/globals.h"

#if __SANITIZE_HWADDRESS__
#define USING_HWADDRESS_SANITIZER
#elif defined(__has_feature)
#if __has_feature(hwaddress_sanitizer)
#define USING_HWADDRESS_SANITIZER
#endif
#endif

#if defined(USING_HWADDRESS_SANITIZER)
#define NO_SANITIZE_HWADDRESS __attribute__((no_sanitize("hwaddress")))
//The memory size of hwasan must be aligned with 16 bytes
#define HWASAN_UNPOISON(ptr, len) __hwasan_tag_memory(ptr, 0, ((len) + 15) & ~15)
#else  // defined(USING_HWADDRESS_SANITIZER)
#define NO_SANITIZE_HWADDRESS
#define HWASAN_UNPOISON(ptr, len)                                                \
  do {                                                                         \
  } while (false && (ptr) == nullptr && (len) == 0)
#endif  // defined(USING_HWADDRESS_SANITIZER)

#endif  // RUNTIME_PLATFORM_HWADDRESS_SANITIZER_H_
