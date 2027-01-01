// A trial for Milestone 0: can the app use the spell checker of Windows itself?
// Says which languages it has, and what it finds in a sentence.
// Build: cl /std:c++17 /EHsc /utf-8 check.cpp ole32.lib
#include <spellcheck.h>
#include <windows.h>
#include <wrl/client.h>

#include <cstdio>
#include <string>

using Microsoft::WRL::ComPtr;

static std::string Utf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide.data(), (int)wide.size(),
                                       nullptr, 0, nullptr, nullptr);
  std::string out(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), (int)wide.size(), out.data(),
                      size, nullptr, nullptr);
  return out;
}

static int Check(ISpellCheckerFactory* factory, const wchar_t* language,
                 const std::wstring& text) {
  BOOL has = FALSE;
  factory->IsSupported(language, &has);
  printf("%s: %s\n", Utf8(language).c_str(), has ? "supported" : "missing");
  if (!has) return -1;
  ComPtr<ISpellChecker> checker;
  if (FAILED(factory->CreateSpellChecker(language, &checker))) return -1;
  ComPtr<IEnumSpellingError> errors;
  if (FAILED(checker->Check(text.c_str(), &errors))) return -1;
  int found = 0;
  ComPtr<ISpellingError> error;
  while (errors->Next(&error) == S_OK) {
    ULONG start = 0, length = 0;
    error->get_StartIndex(&start);
    error->get_Length(&length);
    printf("  found: %s\n", Utf8(text.substr(start, length)).c_str());
    ++found;
    error.Reset();
  }
  return found;
}

int main() {
  if (FAILED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) return 1;
  int result = 1;
  {
    ComPtr<ISpellCheckerFactory> factory;
    if (FAILED(CoCreateInstance(__uuidof(SpellCheckerFactory), nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory)))) {
      printf("no spell checker\n");
    } else {
      const int english =
          Check(factory.Get(), L"en-US", L"The reader wieghs the sentence.");
      Check(factory.Get(), L"es-ES", L"El lector sopesa la frasse.");
      result = english == 1 ? 0 : 1;
    }
  }
  CoUninitialize();
  return result;
}
