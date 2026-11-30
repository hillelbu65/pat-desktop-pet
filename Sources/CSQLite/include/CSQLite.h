#ifndef PAT_CSQLITE_H
#define PAT_CSQLITE_H

#include <stdint.h>

// A small surface over the SQLCipher amalgamation. The declarations match
// the SQLite C API. SQLITE_HAS_CODEC is how SQLCipher exposes sqlite3_key.
typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
typedef int64_t sqlite3_int64;

#define SQLITE_OK 0
#define SQLITE_NOTADB 26
#define SQLITE_ROW 100
#define SQLITE_DONE 101
#define SQLITE_OPEN_READWRITE 0x00000002
#define SQLITE_OPEN_CREATE 0x00000004
#define SQLITE_OPEN_FULLMUTEX 0x00010000
#define SQLITE_NULL 5

int sqlite3_open_v2(const char *filename, sqlite3 **ppDb, int flags, const char *zVfs);
int sqlite3_close(sqlite3 *db);
int sqlite3_close_v2(sqlite3 *db);
int sqlite3_key(sqlite3 *db, const void *pKey, int nKey);
int sqlite3_busy_timeout(sqlite3 *db, int milliseconds);
int sqlite3_prepare_v2(sqlite3 *db, const char *zSql, int nByte, sqlite3_stmt **ppStmt, const char **pzTail);
int sqlite3_step(sqlite3_stmt *statement);
int sqlite3_finalize(sqlite3_stmt *statement);
int sqlite3_reset(sqlite3_stmt *statement);
int sqlite3_bind_null(sqlite3_stmt *statement, int index);
int sqlite3_bind_int(sqlite3_stmt *statement, int index, int value);
int sqlite3_column_type(sqlite3_stmt *statement, int column);
const unsigned char *sqlite3_column_text(sqlite3_stmt *statement, int column);
sqlite3_int64 sqlite3_column_int64(sqlite3_stmt *statement, int column);
const char *sqlite3_errmsg(sqlite3 *db);
void sqlite3_free(void *pointer);

int pat_bind_text(sqlite3_stmt *statement, int index, const char *text);

#endif
