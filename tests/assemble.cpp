// Assembles stdin with AsmTK, the assembler inside the LUA Loader, so its limits (such as short jump
// range) apply to the test too. usage: assemble base out.bin label... ; prints each label's address.
#include <asmjit/x86.h>
#include <asmtk/asmtk.h>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <iterator>
#include <string>
#include <vector>

using namespace asmjit;

int main(int argc, char** argv) {
  uint64_t base = strtoull(argv[1], nullptr, 16);
  std::string source{std::istreambuf_iterator<char>(std::cin), {}};
  CodeHolder code;
  code.init(Environment(Arch::kX64), base);
  x86::Assembler a(&code);
  asmtk::AsmParser parser(&a);
  Error err = parser.parse(source.data(), source.size());
  if (err == Error::kOk) err = code.flatten();
  if (err == Error::kOk) err = code.resolve_cross_section_fixups();
  if (err == Error::kOk) err = code.relocate_to_base(base);
  if (err != Error::kOk) {
    size_t at = parser.current_command_offset();
    fprintf(stderr, "%s near: %s\n", stringify_error(err), source.substr(at, 60).c_str());
    return 1;
  }
  std::vector<uint8_t> out(code.code_size());
  code.copy_flattened_data(out.data(), out.size(), CopySectionFlags::kPadSectionBuffer);
  FILE* f = fopen(argv[2], "wb");
  fwrite(out.data(), 1, out.size(), f);
  fclose(f);
  for (int i = 3; i < argc; i++) printf("%llx ", (unsigned long long)(code.label_offset_from_base(code.label_by_name(argv[i]).id()) + base));
}
