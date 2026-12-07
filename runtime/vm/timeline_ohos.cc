// Copyright (c) 2017, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

#include "vm/globals.h"
#if defined(DART_HOST_OS_OHOS) && defined(SUPPORT_TIMELINE)

#include <cstdlib>
#include <hitrace/trace.h>

#include "vm/isolate.h"
#include "vm/timeline.h"

namespace dart {

// Maximum length for a HiTrace name.
static constexpr int32_t kMaxTraceNameLength = 512;

TimelineEventSystraceRecorder::TimelineEventSystraceRecorder()
    : TimelineEventPlatformRecorder() {
  Timeline::set_recorder_discards_clock_values(true);
}

TimelineEventSystraceRecorder::~TimelineEventSystraceRecorder() = default;

intptr_t TimelineEventSystraceRecorder::PrintSystrace(TimelineEvent* event,
                                                      char* buffer,
                                                      intptr_t buffer_size) {
  // OHOS uses HiTrace API directly instead of Systrace format.
  // This method is provided for compatibility with the base class interface
  // and for testing purposes, but returns an empty string since HiTrace
  // handles the actual event recording.
  if (buffer != nullptr && buffer_size > 0) {
    buffer[0] = '\0';
  }
  return 0;
}

void TimelineEventSystraceRecorder::OnEvent(TimelineEvent* event) {
  if (event == nullptr || event->stream() == nullptr) {
    return;
  }

  // Build trace name: stream_name::label
  char trace_name[kMaxTraceNameLength];
  Utils::SNPrint(trace_name, sizeof(trace_name), "%s::%s",
                 event->stream()->name(), event->label());

  // Map TimelineEvent types to HiTrace API calls
  switch (event->event_type()) {
    case TimelineEvent::kBegin:
      OH_HiTrace_StartTrace(trace_name);
      break;

    case TimelineEvent::kEnd:
      OH_HiTrace_FinishTrace();
      break;

    case TimelineEvent::kAsyncBegin:
    case TimelineEvent::kFlowBegin:
      OH_HiTrace_StartAsyncTrace(trace_name, event->Id());
      break;

    case TimelineEvent::kAsyncEnd:
    case TimelineEvent::kFlowEnd:
      OH_HiTrace_FinishAsyncTrace(trace_name, event->Id());
      break;

    case TimelineEvent::kAsyncInstant:
    case TimelineEvent::kInstant:
      OH_HiTrace_CountTrace(trace_name, 1);
      break;

    case TimelineEvent::kCounter:
      if (event->arguments_length() > 0 && event->arguments()[0].value != nullptr) {
        // Using std::atoll for performance; returns 0 on parse failure.
        int64_t counter_value = std::atoll(event->arguments()[0].value);
        OH_HiTrace_CountTrace(trace_name, counter_value);
      }
      break;

    default:
      // Ignore unsupported event types (kDuration, kNone, kMetadata, kFlowStep, etc.)
      break;
  }
}

}  // namespace dart

#endif  // defined(DART_HOST_OS_OHOS) && defined(SUPPORT_TIMELINE)
