/* The engine's offline-token Known-Answer Test, read for the Ada suite.
 *
 * Ada has no JSON reader in its standard library, so this file loads the KAT
 * with cJSON (already linked for the C SDK) and hands each case to
 * test_offline_token.adb through plain accessors. It reads the engine's file
 * and nothing else: no vector is written here. Cases are numbered from 0,
 * the accepted ones first. */
#define _DEFAULT_SOURCE
#include <cjson/cJSON.h>
#include <sodium.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static cJSON *kat;
static cJSON *accepted, *refused;
static char **envelopes;
static size_t *envelope_lens;

static cJSON *item(int i) {
    int na = cJSON_GetArraySize(accepted);
    return i < na ? cJSON_GetArrayItem(accepted, i) : cJSON_GetArrayItem(refused, i - na);
}

static const char *str_of(cJSON *o, const char *k) {
    cJSON *v = cJSON_GetObjectItemCaseSensitive(o, k);
    return cJSON_IsString(v) ? v->valuestring : "";
}

/* 0 when the file is read, -1 when it is missing or not the KAT. */
int okat_load(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) return -1;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *text = malloc((size_t)n + 1);
    if (!text || fread(text, 1, (size_t)n, f) != (size_t)n) { fclose(f); free(text); return -1; }
    fclose(f);
    text[n] = '\0';
    kat = cJSON_Parse(text);
    free(text);
    accepted = cJSON_GetObjectItemCaseSensitive(kat, "accepted");
    refused = cJSON_GetObjectItemCaseSensitive(kat, "refused");
    if (!cJSON_IsArray(accepted) || !cJSON_IsArray(refused) || sodium_init() < 0) return -1;

    int total = cJSON_GetArraySize(accepted) + cJSON_GetArraySize(refused);
    envelopes = calloc((size_t)total, sizeof *envelopes);
    envelope_lens = calloc((size_t)total, sizeof *envelope_lens);
    if (!envelopes || !envelope_lens) return -1;
    /* Three forms: `envelope` (encode it as JSON), `envelope_text` (the
     * string as it is), `envelope_b64` (the decoded bytes). */
    for (int i = 0; i < total; i++) {
        cJSON *c = item(i);
        cJSON *t = cJSON_GetObjectItemCaseSensitive(c, "envelope_text");
        cJSON *b = cJSON_GetObjectItemCaseSensitive(c, "envelope_b64");
        if (cJSON_IsString(t)) {
            envelopes[i] = strdup(t->valuestring);
            envelope_lens[i] = strlen(t->valuestring);
        } else if (cJSON_IsString(b)) {
            size_t len = strlen(b->valuestring);
            envelopes[i] = malloc(len + 1);
            if (sodium_base642bin((unsigned char *)envelopes[i], len, b->valuestring, len, NULL,
                                  &envelope_lens[i], NULL, sodium_base64_VARIANT_ORIGINAL) != 0)
                return -1;
        } else {
            envelopes[i] = cJSON_PrintUnformatted(cJSON_GetObjectItemCaseSensitive(c, "envelope"));
            envelope_lens[i] = envelopes[i] ? strlen(envelopes[i]) : 0;
        }
        if (!envelopes[i]) return -1;
    }
    return 0;
}

const char *okat_kid(void) { return str_of(kat, "kid"); }
const char *okat_pubkey(void) { return str_of(kat, "pubkey_b64"); }
int okat_accepted(void) { return cJSON_GetArraySize(accepted); }
int okat_refused(void) { return cJSON_GetArraySize(refused); }

const char *okat_name(int i) { return str_of(item(i), "name"); }
const char *okat_envelope(int i) { return envelopes[i]; }
size_t okat_envelope_len(int i) { return envelope_lens[i]; }
const char *okat_product(int i) { return str_of(item(i), "product_slug"); }
long long okat_now(int i) {
    return (long long)cJSON_GetObjectItemCaseSensitive(item(i), "now")->valuedouble;
}
/* "" for an accepted case. */
const char *okat_reason(int i) { return str_of(item(i), "reason"); }

static cJSON *payload(int i) { return cJSON_GetObjectItemCaseSensitive(item(i), "payload"); }

const char *okat_field(int i, const char *field) { return str_of(payload(i), field); }

long long okat_time(int i, const char *field) {
    struct tm tm = {0};
    if (sscanf(okat_field(i, field), "%4d-%2d-%2dT%2d:%2d:%2dZ", &tm.tm_year, &tm.tm_mon,
               &tm.tm_mday, &tm.tm_hour, &tm.tm_min, &tm.tm_sec) != 6) return -1;
    tm.tm_year -= 1900;
    tm.tm_mon -= 1;
    return (long long)timegm(&tm);
}

/* -1 when the payload has no quantity. */
int okat_quantity(int i) {
    cJSON *q = cJSON_GetObjectItemCaseSensitive(payload(i), "quantity");
    return cJSON_IsNumber(q) ? (int)q->valuedouble : -1;
}

/* -1 when the payload has no max_activations. */
int okat_max_activations(int i) {
    cJSON *q = cJSON_GetObjectItemCaseSensitive(payload(i), "max_activations");
    return cJSON_IsNumber(q) ? (int)q->valuedouble : -1;
}

/* -1 when the payload has no scope. */
int okat_scope_len(int i) {
    cJSON *s = cJSON_GetObjectItemCaseSensitive(payload(i), "scope");
    return cJSON_IsArray(s) ? cJSON_GetArraySize(s) : -1;
}
const char *okat_scope(int i, int j) {
    return cJSON_GetArrayItem(cJSON_GetObjectItemCaseSensitive(payload(i), "scope"), j)->valuestring;
}

int okat_meta_len(int i) {
    cJSON *m = cJSON_GetObjectItemCaseSensitive(payload(i), "metadata");
    return cJSON_IsObject(m) ? cJSON_GetArraySize(m) : 0;
}
const char *okat_meta_key(int i, int j) {
    return cJSON_GetArrayItem(cJSON_GetObjectItemCaseSensitive(payload(i), "metadata"), j)->string;
}
const char *okat_meta_value(int i, int j) {
    return cJSON_GetArrayItem(cJSON_GetObjectItemCaseSensitive(payload(i), "metadata"), j)->valuestring;
}
