#include "codec_prefix.h"
#include "../../Vendor/SQLCipher/sqlite3.c"

// Copies the text during bind, so the caller can free its buffer immediately.
int pat_bind_text(sqlite3_stmt *statement, int index, const char *text) {
  if (statement == 0 || text == 0) {
    return SQLITE_MISUSE;
  }
  return sqlite3_bind_text(statement, index, text, -1, SQLITE_TRANSIENT);
}
