/* For xplanet, which compares a stream with NULL, as C++98's streams allowed (their conversion to void *, null
   when the stream had failed): `while (infile.getline(line, n) != NULL)`. C++11's streams convert only to bool,
   and with NULL a nullptr that comparison does not compile. These say what it meant. Given to every C++ file
   by -include (OSSys's own; GPL-3.0-or-later). */
#ifdef __cplusplus
#include <cstddef>
#include <istream>
inline bool operator!=(const std::istream &s, std::nullptr_t) { return !s.fail(); }
inline bool operator==(const std::istream &s, std::nullptr_t) { return s.fail(); }
#endif
