// fib.c: recursive Fibonacci, same algorithm as fib.aln
#include <stdint.h>
#include <stdio.h>

static int64_t fib(int64_t arg_n) {
    if (arg_n < 2) { return arg_n; }
    return fib(arg_n - 1) + fib(arg_n - 2);
}

int main(void) {
    printf("%lld\n", (long long)fib(42)); // 267914296
    return 0;
}
