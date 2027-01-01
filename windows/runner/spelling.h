#ifndef RUNNER_SPELLING_H_
#define RUNNER_SPELLING_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

// Lets the app use the spell checker of Windows: see docs/decisions/spelling.md.
// The Dart side is lib/data/spelling.dart.
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> OpenSpelling(
    flutter::BinaryMessenger* messenger);

#endif  // RUNNER_SPELLING_H_
