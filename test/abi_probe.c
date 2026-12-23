/*
 * ABI conformance probe for the Ada SDK test.
 *
 * Reports sizeof() and offsetof() of the real `sawabona_config` struct straight
 * from the C header, so the Ada side (Abi_Config_Layout_Ok) can assert its
 * hand-written C_Config mirror still matches the C ABI byte-for-byte. If a field
 * is added/removed/reordered in sawabona.h without the Ada mirror following, the
 * numbers diverge and the Ada test fails — catching the exact class of bug where
 * a missing tail field made sawabona_client_new read past the Ada struct.
 */
#include <stddef.h>
#include "sawabona.h"

size_t sawabona_abi_sizeof_config(void) {
    return sizeof(sawabona_config);
}

size_t sawabona_abi_offset_allow_unsigned_fallback(void) {
    return offsetof(sawabona_config, allow_unsigned_fallback);
}

size_t sawabona_abi_offset_require_signed(void) {
    return offsetof(sawabona_config, require_signed);
}

size_t sawabona_abi_offset_allow_insecure_offline_cache(void) {
    return offsetof(sawabona_config, allow_insecure_offline_cache);
}

size_t sawabona_abi_offset_allow_insecure_http(void) {
    return offsetof(sawabona_config, allow_insecure_http);
}

/*
 * Same guard for `sawabona_validation`. This struct is read back FROM the C
 * SDK rather than passed to it, so drift shows up as fields that silently
 * decode as each other's values — `plan_name` returning the tier, the device
 * counts reading pointer bits — with no crash and no diagnostic. The `tier`
 * field sits between `plan` and `plan_name`, so an Ada mirror that appends it
 * at the end instead of inserting it there compiles and links fine.
 */
size_t sawabona_abi_sizeof_validation(void) {
    return sizeof(sawabona_validation);
}

size_t sawabona_abi_offset_plan(void) {
    return offsetof(sawabona_validation, plan);
}

size_t sawabona_abi_offset_tier(void) {
    return offsetof(sawabona_validation, tier);
}

size_t sawabona_abi_offset_plan_name(void) {
    return offsetof(sawabona_validation, plan_name);
}

size_t sawabona_abi_offset_device_count(void) {
    return offsetof(sawabona_validation, device_count);
}
