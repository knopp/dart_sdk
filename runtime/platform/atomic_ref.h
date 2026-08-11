// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

#ifndef RUNTIME_PLATFORM_ATOMIC_REF_H_
#define RUNTIME_PLATFORM_ATOMIC_REF_H_

// Compatibility shim: provides DART_ATOMIC_REF, a drop-in for std::atomic_ref
// (C++20) that works on toolchains whose libc++ lacks it (e.g. OHOS's
// libcxx_ohos). Callers write DART_ATOMIC_REF<T>(addr) or DART_ATOMIC_REF(addr)
// in place of std::atomic_ref<T>(addr) / std::atomic_ref(addr).
//
// When the library advertises support via __cpp_lib_atomic_ref, the macro
// expands to std::atomic_ref directly; otherwise it expands to
// dart::AtomicRefCompat, which implements the same interface on top of
// reinterpret_cast<std::atomic<T>*> (the pre-C++20 idiom). Flip
// DART_USE_STD_ATOMIC_REF on the command line to force a path.

#include <atomic>

#if !defined(DART_USE_STD_ATOMIC_REF)
#if defined(__cpp_lib_atomic_ref) && __cpp_lib_atomic_ref >= 201807L
#define DART_USE_STD_ATOMIC_REF 1
#else
#define DART_USE_STD_ATOMIC_REF 0
#endif
#endif  // !defined(DART_USE_STD_ATOMIC_REF)

#if DART_USE_STD_ATOMIC_REF

#define DART_ATOMIC_REF std::atomic_ref

#else

namespace dart {

template <typename T>
class AtomicRefCompat {
 public:
  explicit AtomicRefCompat(T& ref)
      : ptr_(reinterpret_cast<std::atomic<T>*>(&ref)) {}

  T load(std::memory_order order = std::memory_order_seq_cst) const {
    return ptr_->load(order);
  }

  void store(T value,
             std::memory_order order = std::memory_order_seq_cst) {
    ptr_->store(value, order);
  }

  T exchange(T value,
             std::memory_order order = std::memory_order_seq_cst) {
    return ptr_->exchange(value, order);
  }

  T fetch_add(T arg,
              std::memory_order order = std::memory_order_seq_cst) {
    return ptr_->fetch_add(arg, order);
  }

  T fetch_sub(T arg,
              std::memory_order order = std::memory_order_seq_cst) {
    return ptr_->fetch_sub(arg, order);
  }

  T fetch_and(T arg,
              std::memory_order order = std::memory_order_seq_cst) {
    return ptr_->fetch_and(arg, order);
  }

  T fetch_or(T arg,
             std::memory_order order = std::memory_order_seq_cst) {
    return ptr_->fetch_or(arg, order);
  }

  T fetch_xor(T arg,
              std::memory_order order = std::memory_order_seq_cst) {
    return ptr_->fetch_xor(arg, order);
  }

  bool compare_exchange_weak(T& expected,
                             T desired,
                             std::memory_order order) {
    return ptr_->compare_exchange_weak(expected, desired, order);
  }

  bool compare_exchange_strong(T& expected,
                               T desired,
                               std::memory_order order) {
    return ptr_->compare_exchange_strong(expected, desired, order);
  }

 private:
  std::atomic<T>* ptr_;
};

}  // namespace dart

#define DART_ATOMIC_REF ::dart::AtomicRefCompat

#endif  // DART_USE_STD_ATOMIC_REF

#endif  // RUNTIME_PLATFORM_ATOMIC_REF_H_
