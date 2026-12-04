# Lightweight prelude for compiler specs

Some compiler specs used to rely on the full prelude. This has two issues:

1. the full prelude is a moving target, any change may affect the
   reproducibility of regressions;
2. analyzing and compiling the full prelude is painfully slow.

This `src` folder implements an alternative lightweight prelude to fix those
legacy compiler specs to use a small, non-moving and dramatically faster to
compile than the full prelude.

## Usage

1. A self-contained standalone simplified reproduction must always be attempted.
   It must be preferred over the next alternatives.

2. The lightweight prelude may be used in some cases, but only to avoid some
   repetitions. It must be preferred over the full prelude.

3. The full prelude may only be used when testing features that only the stdlib
   can provide — consider a std spec instead.
