// Forward R shared library registration to Rust extendr_module!
#include <R_ext/Error.h>

void R_init_rword_extendr(void *dll);

void rword_ts_abort(void) {
    Rf_error("rword: tree-sitter memory allocation failed");
}

void R_init_rword(void *dll) {
    R_init_rword_extendr(dll);
}
