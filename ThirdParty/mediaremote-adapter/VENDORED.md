# mediaremote-adapter (vendored)

- Source: https://github.com/ungive/mediaremote-adapter
- Version: v0.9.1, commit ca788dc4375c50433e64c7891a8002eda2018a3d
- License: BSD 3-Clause, see `LICENSE`

Only the parts needed to build the framework and run the script are copied, unmodified:
`src/adapter`, `src/private`, `src/utility`, `src/test/NowPlayingTest.h` (a header the
adapter imports), `include`, `bin/mediaremote-adapter.pl` and `LICENSE`.
`scripts/build.sh` compiles it with clang; CMake is not needed.
