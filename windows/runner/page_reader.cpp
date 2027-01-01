#include "page_reader.h"

#include <windows.h>

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Globalization.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Ocr.h>
#include <winrt/Windows.Storage.Streams.h>

#include <cstring>
#include <string>
#include <thread>

using winrt::Windows::Graphics::Imaging::BitmapPixelFormat;
using winrt::Windows::Graphics::Imaging::SoftwareBitmap;
using winrt::Windows::Media::Ocr::OcrEngine;
using winrt::Windows::Storage::Streams::Buffer;

namespace {

OcrEngine Engine() {
  OcrEngine engine = OcrEngine::TryCreateFromUserProfileLanguages();
  if (engine) return engine;
  // Another language with the same letters is better than none.
  for (const auto& language : OcrEngine::AvailableRecognizerLanguages()) {
    engine = OcrEngine::TryCreateFromLanguage(language);
    if (engine) return engine;
  }
  return nullptr;
}

int32_t Read(const uint8_t* grey, int32_t width, int32_t height, uint8_t* words,
             int32_t room) {
  const OcrEngine engine = Engine();
  if (!engine) return -1;
  const uint32_t size = static_cast<uint32_t>(width) * height;
  Buffer buffer(size);
  std::memcpy(buffer.data(), grey, size);
  buffer.Length(size);
  const SoftwareBitmap picture = SoftwareBitmap::CreateCopyFromBuffer(
      buffer, BitmapPixelFormat::Gray8, width, height);
  std::string text;
  for (const auto& line : engine.RecognizeAsync(picture).get().Lines()) {
    text += winrt::to_string(line.Text());
    text += '\n';
  }
  if (text.size() > static_cast<size_t>(room)) return -2;
  std::memcpy(words, text.data(), text.size());
  return static_cast<int32_t>(text.size());
}

}  // namespace

int32_t gr0weth_read_page(const uint8_t* grey, int32_t width, int32_t height,
                          uint8_t* words, int32_t room) {
  int32_t length = -2;
  // On a thread of its own, because waiting needs a free-threaded one.
  std::thread([&] {
    try {
      winrt::init_apartment();
      length = Read(grey, width, height, words, room);
    } catch (...) {
      length = -2;
    }
  }).join();
  return length;
}
