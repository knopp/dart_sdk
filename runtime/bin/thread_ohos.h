// Copyright (c) 2012, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

#ifndef RUNTIME_BIN_THREAD_OHOS_H_
#define RUNTIME_BIN_THREAD_OHOS_H_

#if !defined(RUNTIME_BIN_THREAD_H_)
#error Do not include thread_ohos.h directly; use thread.h instead.
#endif

#include <pthread.h>

#include "platform/assert.h"
#include "platform/globals.h"

namespace dart {
namespace bin {

typedef pthread_t ThreadId;

}  // namespace bin
}  // namespace dart

#endif  // RUNTIME_BIN_THREAD_OHOS_H_
