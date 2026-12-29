#include "SMC.h"

_Static_assert(sizeof(SMCKeyData_vers_t) == 6, "SMCKeyData_vers_t must be 6 bytes");
_Static_assert(sizeof(SMCKeyData_pLimitData_t) == 16, "SMCKeyData_pLimitData_t must be 16 bytes");
_Static_assert(sizeof(SMCKeyData_keyInfo_t) == 12, "SMCKeyData_keyInfo_t must be 12 bytes");
_Static_assert(sizeof(SMCKeyData_t) == 80, "SMCKeyData_t must be 80 bytes");
