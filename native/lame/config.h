/* Minimal cross-platform config.h for the vendored libmp3lame 3.100 sources.
   Used by native/lingji_core/build.rs via the `cc` crate. */
#ifndef LINGJI_LAME_CONFIG_H
#define LINGJI_LAME_CONFIG_H

#include <stdint.h>
#include <stddef.h>

#define STDC_HEADERS 1
#define ieee754_float32_t float
#define HAVE_STDINT_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_ERRNO_H 1
#define HAVE_FCNTL_H 1
#define HAVE_MEMCPY 1
#define HAVE_STRCHR 1
#define HAVE_STRING_H 1
#define HAVE_MATH_H 1
#define HAVE_LIMITS_H 1
#define HAVE_FLOAT_H 1

/* Portable C paths only: avoids target-specific SSE/NEON assembly in quantize.c
   while keeping MP3 export fast enough (encoding is far cheaper than ASR). */

#endif
