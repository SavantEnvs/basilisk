// Leak detection off at build time (ASan/UBSan stay active); see docs/rules/c.md.
extern "C" int __lsan_is_turned_off() { return 1; }
