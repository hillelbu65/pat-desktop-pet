#ifndef PAT_CODEC_PREFIX_H
#define PAT_CODEC_PREFIX_H

// Compiled into the SQLCipher amalgamation before any of its headers.
// Apple builds use CommonCrypto. Everywhere else uses OpenSSL's libcrypto.
#if defined(__APPLE__)
#define SQLCIPHER_CRYPTO_CC 1
#else
#define SQLCIPHER_CRYPTO_OPENSSL 1
#endif

#define SQLITE_HAS_CODEC 1
#define SQLITE_TEMP_STORE 2
#define SQLITE_EXTRA_INIT sqlcipher_extra_init
#define SQLITE_EXTRA_SHUTDOWN sqlcipher_extra_shutdown
#define SQLITE_THREADSAFE 1
#define SQLITE_OMIT_LOAD_EXTENSION 1
#define SQLCIPHER_OMIT_DEFAULT_LOGGING 1

#endif
