#ifndef RWORD_CRAN_SHIMS_H
#define RWORD_CRAN_SHIMS_H
#include <stdlib.h>
extern void rword_ts_abort(void);
#undef abort
#define abort() rword_ts_abort()
#endif
