# Third-party notices

## SQLCipher

PAT stores its database with [SQLCipher](https://github.com/sqlcipher/sqlcipher) 4.20.0 (SQLite baseline 3.54.1). The amalgamation is in `Vendor/SQLCipher`. It is compiled into PAT. PAT does not download it at build time.

SQLCipher is a BSD-style license from ZETETIC LLC. The name of ZETETIC LLC is not used here to endorse PAT. SQLite, which the amalgamation is built on, is in the public domain: https://sqlite.org/copyright.html

```
Copyright (c) 2025, ZETETIC LLC
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:
    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above copyright
      notice, this list of conditions and the following disclaimer in the
      documentation and/or other materials provided with the distribution.
    * Neither the name of the ZETETIC LLC nor the
      names of its contributors may be used to endorse or promote products
      derived from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY ZETETIC LLC ''AS IS'' AND ANY
EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL ZETETIC LLC BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## OpenPets

The floating pet window is PAT's own AppKit code. The idea of a desktop pet that lives in a borderless panel is one PAT shares with [OpenPets](https://github.com/alterhq/openpets) (MIT, Copyright (c) 2026 OpenPets contributors). No OpenPets source code is included in this repository, and PAT is not a copy of that project.
