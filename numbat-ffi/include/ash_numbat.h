#ifndef ASH_NUMBAT_H
#define ASH_NUMBAT_H

typedef struct AshCalc AshCalc;

/// rates_xml: ECB eurofxref-daily.xml body, or NULL. Returns NULL on failure.
AshCalc *ash_calc_new(const char *rates_xml);
/// Returns a result to free with ash_string_free, or NULL if not a calculation.
char *ash_calc_eval(AshCalc *calc, const char *input);
void ash_calc_free(AshCalc *calc);
void ash_string_free(char *s);

#endif
