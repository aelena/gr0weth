#include "spelling.h"

#include <flutter/standard_method_codec.h>
#include <spellcheck.h>
#include <windows.h>
#include <wrl/client.h>

#include <map>
#include <string>

#include "utils.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

std::wstring Wide(const std::string& text) {
  if (text.empty()) return {};
  const int size = MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                       static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      wide.data(), size);
  return wide;
}

// Every string of a list that Windows hands out one by one.
EncodableList Strings(IEnumString* from, size_t most) {
  EncodableList all;
  LPOLESTR text = nullptr;
  while (all.size() < most && from->Next(1, &text, nullptr) == S_OK) {
    all.push_back(EncodableValue(Utf8FromUtf16(text)));
    CoTaskMemFree(text);
  }
  return all;
}

class Spelling {
 public:
  Spelling() {
    CoCreateInstance(__uuidof(SpellCheckerFactory), nullptr,
                     CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory_));
  }

  EncodableList Languages() {
    ComPtr<IEnumString> names;
    if (!factory_ || FAILED(factory_->get_SupportedLanguages(&names))) return {};
    return Strings(names.Get(), 200);
  }

  // Start and length of each mistake, in UTF-16 units as in Dart.
  EncodableList Check(const std::string& language, const std::string& text) {
    EncodableList found;
    ISpellChecker* checker = For(language);
    ComPtr<IEnumSpellingError> errors;
    if (!checker || FAILED(checker->Check(Wide(text).c_str(), &errors))) {
      return found;
    }
    ComPtr<ISpellingError> error;
    while (errors->Next(&error) == S_OK) {
      ULONG start = 0, length = 0;
      error->get_StartIndex(&start);
      error->get_Length(&length);
      found.push_back(EncodableValue(static_cast<int32_t>(start)));
      found.push_back(EncodableValue(static_cast<int32_t>(length)));
      error.Reset();
    }
    return found;
  }

  EncodableList Suggest(const std::string& language, const std::string& word) {
    ISpellChecker* checker = For(language);
    ComPtr<IEnumString> words;
    if (!checker || FAILED(checker->Suggest(Wide(word).c_str(), &words))) {
      return {};
    }
    return Strings(words.Get(), 5);
  }

  void Add(const std::string& language, const std::string& word) {
    if (ISpellChecker* checker = For(language)) {
      checker->Add(Wide(word).c_str());
    }
  }

 private:
  ISpellChecker* For(const std::string& language) {
    auto& checker = checkers_[language];
    if (!checker && factory_) {
      factory_->CreateSpellChecker(Wide(language).c_str(), &checker);
    }
    return checker.Get();
  }

  ComPtr<ISpellCheckerFactory> factory_;
  std::map<std::string, ComPtr<ISpellChecker>> checkers_;
};

std::string Argument(const EncodableMap& all, const char* name) {
  const auto found = all.find(EncodableValue(name));
  if (found == all.end()) return {};
  const auto* text = std::get_if<std::string>(&found->second);
  return text ? *text : std::string();
}

}  // namespace

std::unique_ptr<flutter::MethodChannel<EncodableValue>> OpenSpelling(
    flutter::BinaryMessenger* messenger) {
  auto channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "gr0weth/spelling",
      &flutter::StandardMethodCodec::GetInstance());
  auto spelling = std::make_shared<Spelling>();
  channel->SetMethodCallHandler([spelling](const auto& call, auto result) {
    const auto* given = std::get_if<EncodableMap>(call.arguments());
    const EncodableMap arguments = given ? *given : EncodableMap();
    const std::string language = Argument(arguments, "language");
    const std::string text = Argument(arguments, "text");
    if (call.method_name() == "languages") {
      result->Success(EncodableValue(spelling->Languages()));
    } else if (call.method_name() == "check") {
      result->Success(EncodableValue(spelling->Check(language, text)));
    } else if (call.method_name() == "suggest") {
      result->Success(EncodableValue(spelling->Suggest(language, text)));
    } else if (call.method_name() == "add") {
      spelling->Add(language, text);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  return channel;
}
