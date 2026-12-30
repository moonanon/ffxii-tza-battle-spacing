/* Runs the hook and the game's own push routine, with bodies made up here that do not touch each other.
 * usage: hook_harness FFXII_TZA.exe stub.bin stub_base hook count orders walk walkers goals lead */
#define _GNU_SOURCE
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#define F(a) (*(float *)(uintptr_t)(a))
#define I(a) (*(int32_t *)(uintptr_t)(a))
#define W(a) (*(uint16_t *)(uintptr_t)(a))
#define B(a) (*(uint8_t *)(uintptr_t)(a))
#define API __attribute__((ms_abi))
#define BODY(n) (0x2b4e4c0u + (n) * 0x130u)
static unsigned char *slurp(const char *p, long *n) {
  FILE *f = fopen(p, "rb"); if (!f) { perror(p); exit(2); }
  fseek(f, 0, SEEK_END); *n = ftell(f); rewind(f);
  unsigned char *b = malloc(*n); if (fread(b, 1, *n, f) != (size_t)*n) exit(2);
  fclose(f); return b;
}
static void map(uintptr_t at, size_t n) {
  if (mmap((void *)at, n, 7, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0) != (void *)at) { perror("mmap"); exit(2); }
}
static void redirect(uintptr_t at, void *to) {
  unsigned char c[12] = {0x48, 0xb8}; memcpy(c + 2, &to, 8); c[10] = 0xff; c[11] = 0xe0; memcpy((void *)at, c, 12);
}
static API float cosine(float x) { return cosf(x); }
static API float sine(float x) { return sinf(x); }
static API double root(double x) { return sqrt(x); }
/* Calls the game's instruction at 0x304cd8 as its action code does: rdi = actor, rcx = its walk data, rdx and r8 = goals. */
__attribute__((naked)) static void walk_call(void *actor, void *data, void *goal, void *from) {
  (void)actor; (void)data; (void)goal; (void)from;
  __asm__("push %rbx; sub $0x20,%rsp; mov %rcx,%r8; mov %rsi,%rcx; mov $0x304cd8,%eax; call *%rax; add $0x20,%rsp; pop %rbx; ret");
}
/* Stand-ins for what the walking code asks the rest of the game. */
static int walked;
static API int none(void) { return 0; }
static API int yes(void) { return 1; }
static API float nought(void) { return 0; }
static API void walker(void *s) { (void)s; walked = 1; }
static API float distance(const float *a, const float *b) { return hypotf(a[0] - b[0], a[2] - b[2]); }
static void *self;
static API void *who(void) { return self; }
static int bad;
static void check(const char *what, int ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); bad |= !ok; }
static int near(float a, float b) { return fabsf(a - b) < 1e-4f; }
int main(int c, char **v) {
  if (c != 11) return 2;
  long n, size; unsigned char *exe = slurp(v[1], &n), *stub = slurp(v[2], &size);
  uintptr_t base = 0x120000, a[8]; for (int i = 0; i < 8; i++) a[i] = strtoul(v[3 + i], 0, 16);
  uint32_t pe = *(uint32_t *)(exe + 0x3c);
  map(base, (*(uint32_t *)(exe + pe + 24 + 56) + 0xfff) & ~0xfffu); map(a[0], 0x10000);
  unsigned char *s = exe + pe + 24 + *(uint16_t *)(exe + pe + 20);
  for (int i = *(uint16_t *)(exe + pe + 6); i--; s += 40)
    memcpy((void *)(base + *(uint32_t *)(s + 12)), exe + *(uint32_t *)(s + 20), *(uint32_t *)(s + 16));
  memcpy((void *)a[0], stub, size);
  check("the hooked bytes are the expected ones", !memcmp((void *)0x314244, "\xe8\x27\x6a\x0c\x00", 5));
  redirect(0x861f08, cosine); redirect(0x861f0e, sine); redirect(0x861f5c, root); redirect(0x861f14, root);
  int32_t rel = a[1] - 0x314249; memcpy((void *)0x314245, &rel, 4);
  B(0x314249) = 0xc3;  /* return after the hooked call */
  void (API *step)(void) = (void *)0x314237;  /* sets up the call, as the game does */

  /* three bodies in the list of those in use: 3 and 4 far apart, 5 on its own */
  int used[] = {3, 4, 5};
  for (int i = 0; i < 3; i++) {
    uintptr_t b = BODY(used[i]);
    W(b) = i ? used[i - 1] : 0xffff; W(b + 2) = i < 2 ? used[i + 1] : 0xffff; W(b + 4) = used[i];
    B(b + 7) = 1; F(b + 8) = 1; F(b + 0x30) = 10 * i; F(b + 0xe0) = 2; F(b + 0xf0) = F(b + 0xf4) = 0.5f;
  }
  W(0x2b57cc0) = 3;
  unsigned char old[128 * 0x130]; memcpy(old, (void *)BODY(0), sizeof old);
  step(); check("without an order nobody is pushed", !F(BODY(3) + 0x100) && !F(BODY(4) + 0x100) && !B(BODY(3) + 0xec));

  I(a[3]) = 4; F(a[3] + 4) = 0.01f; F(a[3] + 8) = -0.02f; I(a[3] + 12) = 5; F(a[3] + 16) = 0.03f; F(a[3] + 20) = 0; I(a[2]) = 2;
  step();
  check("an order pushes its body", near(F(BODY(4) + 0x100), 0.01f) && near(F(BODY(4) + 0x108), -0.02f) && B(BODY(4) + 0xec) == 1);
  check("the next order too", near(F(BODY(5) + 0x100), 0.03f) && B(BODY(5) + 0xec) == 1);
  check("and nobody else", !B(BODY(3) + 0xec) && !F(BODY(3) + 0x100));
  check("the orders are taken", I(a[2]) == 0);
  step(); check("and carried out once", near(F(BODY(4) + 0x100), 0.01f));

  memcpy((void *)BODY(0), old, sizeof old);
  I(a[3]) = 128; I(a[3] + 12) = -1; I(a[2]) = 2; step(); I(a[2]) = 33; step(); I(a[2]) = -1; step();
  check("a body that does not exist, or too many orders, change nothing", !memcmp(old, (void *)BODY(0), sizeof old) && I(a[2]) == 0);

  check("the walk call is the expected one", !memcmp((void *)0x304cd8, "\xe8\x33\x44\x01\x00", 5));
  rel = a[4] - 0x304cdd; memcpy((void *)0x304cd9, &rel, 4); B(0x304cdd) = 0xc3;
  static unsigned char one[0xf50] __attribute__((aligned(16))), two[0xf50];
  float goal[4] = {1, 2, 3, 1}, from[4] = {4, 5, 6, 1};
  float *data = (float *)(one + 0x80);
  int *way = (int *)(one + 0x80 + 0x40); *(int *)(one + 0x76c) = 1000;
  walk_call(one, data, goal, from);
  check("without an entry the game's own goal stays", data[0x20] == 1 && data[0x21] == 2 && data[0x22] == 3 && data[0x24] == 4 && data[0x26] == 6);
  *(uint64_t *)a[6] = (uintptr_t)two; *(uint64_t *)(a[6] + 24) = (uintptr_t)one;
  F(a[6] + 32) = 7; F(a[6] + 36) = 8; F(a[6] + 40) = 9; I(a[5]) = 2;
  walk_call(one, data, goal, from);
  check("an entry changes both places of its actor", data[0x20] == 7 && data[0x21] == 8 && data[0x22] == 9 && data[0x24] == 7 && data[0x26] == 9);
  check("and how near counts as there", near(data[0x34], 0.3f) && data[0x23] == 1);
  check("they walk the plain way", *way == 0);
  *(int *)(one + 0x768) = 1000; goal[0] = 1; walk_call(one, data, goal, from);
  check("once charged the game's own goal and way are back", data[0x20] == 1 && *way == 1); *(int *)(one + 0x768) = 0;
  I(a[5]) = 1; goal[0] = 1; goal[1] = 2; goal[2] = 3;
  walk_call(one, data, goal, from); check("an entry past the count is ignored", data[0x20] == 1);
  I(a[5]) = 33; walk_call(one, data, goal, from); check("and so is a count that cannot be", data[0x20] == 1);

  /* the game's walking routine: 3 m from the goal, with the target well within a bow's range */
  redirect(0x33a720, walker); redirect(0x33bfb0, none); redirect(0x2f8e70, none); redirect(0x253b90, none);
  redirect(0x236820, who); redirect(0x31b7e0, none); redirect(0x3341a0, none); redirect(0x33d660, yes);
  redirect(0x337a50, none); redirect(0x3343d0, none); redirect(0x3364d0, nought); redirect(0x33bc80, none);
  redirect(0x4687f0, nought); redirect(0x4686d0, distance); redirect(0x33cb70, nought);
  static unsigned char state[0x200], view[0x200], record0[0x100]; self = one;
  float *at = (float *)view;
  at[8] = at[12] = 3; at[16] = -4;               /* goal and what it is measured from, and the target */
  *(void **)(view + 0xf0) = one; *(void **)(view + 0xf8) = two; *(void **)(view + 0x100) = state; *(void **)(view + 0x108) = data;
  *(void **)(one + 0x698) = record0; F(view + 0xac) = 0.3f; data[0x34] = 0.3f;
  data[0x48] = 9.5f; data[0x49] = 11.5f; data[0x4a] = 13.5f; data[0x3e] = 2; data[0x3f] = 5; I(one + 0x80 + 0x150) = -1;
  void (API *stroll)(void *) = (void *)0x33bed0;
  *way = 1; stroll(view); check("in the way used for attacks nobody within range takes a step", !walked);
  *way = 0; memset(state, 0, sizeof state); stroll(view); check("in the plain way they walk", walked && F(view + 0xb0) > 1);

  /* the game's own "may they walk by themselves", for the leader */
  check("the gambit call is the expected one", !memcmp((void *)0x325e36, "\xe8\x95\x5e\xfe\xff", 5));
  static unsigned char record[0x100];
  int (API *may)(void *) = (void *)0x325d90;
  *(void **)(one + 0x698) = record; *(int *)(one + 8) = I(0x22c7fe0) = 77; one[0x6b4] = 4;
  int off = may(one); record[0] = 4; int on = may(one); record[0] = 0;
  check("the game walks a leader only with gambits on", !off && on);
  rel = a[7] - 0x325e3b; memcpy((void *)0x325e37, &rel, 4);
  I(a[5]) = 0; off = may(one); record[0] = 4; on = may(one); record[0] = 0;
  check("without an entry that stays so", !off && on);
  I(a[5]) = 2; check("with an entry they walk without gambits", may(one));
  *(uint64_t *)one = 0x40000; check("but not while the player moves them", !may(one)); *(uint64_t *)one = 0;
  one[0x6b4] = 5; check("nor once the action goes off", !may(one)); one[0x6b4] = 4;
  record[0x3c] = 1; check("nor when a status keeps them from moving", !may(one)); record[0x3c] = 0;
  return bad;
}
