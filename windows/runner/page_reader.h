#ifndef RUNNER_PAGE_READER_H_
#define RUNNER_PAGE_READER_H_

#include <cstdint>

// Makes out the words in the picture of a page, one byte of grey for each
// point, with the text recognition of Windows. Writes the lines to `words` as
// UTF-8 and returns how many bytes they take: -1 when Windows reads none of the
// user's languages, -2 when it fails. Answers only when it is done.
// The Dart side is lib/data/page_reader.dart.
extern "C" __declspec(dllexport) int32_t gr0weth_read_page(
    const uint8_t* grey, int32_t width, int32_t height, uint8_t* words,
    int32_t room);

#endif  // RUNNER_PAGE_READER_H_
