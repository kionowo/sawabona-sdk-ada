--  Sawabona Ada SDK — a thin Ada facade over the verified C SDK (libsawabona),
--  which in turn binds the shared proof kernel through libsawabona_proof_ffi.
--  Reusing the C client keeps the proof + HTTP + cache logic single-sourced; the
--  proof is byte-identical to every other SDK. This package exposes idiomatic
--  Ada types (Strings, vectors, exceptions) over the C ABI.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Containers.Indefinite_Vectors;
with Ada.Containers.Indefinite_Ordered_Maps;
with Interfaces;
with Interfaces.C;
with Interfaces.C.Strings;
with Interfaces.C.Pointers;
with System;

package Sawabona is

   package String_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Positive, Element_Type => String);
   subtype String_Vector is String_Vectors.Vector;

   package String_Maps is new Ada.Containers.Indefinite_Ordered_Maps
     (Key_Type => String, Element_Type => String);
   subtype String_Map is String_Maps.Map;

   --  The hosted engine's trust anchor, embedded in the binary. A client whose
   --  Server_URL host is Hosted_Host (exact match, case-insensitive) trusts
   --  this key in addition to Trusted_Kids; for any other host nothing is
   --  added. Embedded rather than fetched: a licence's adversary is the
   --  machine's own user, who can install a CA and answer any https request,
   --  so a key fetched at run time anchors nothing.
   --
   --  Canonical source: docs/hosted-trust-anchors.json in the engine
   --  repository (sawabona). The C SDK this package delegates to carries the
   --  same values (SAWABONA_HOSTED_*) and is what applies them.
   Hosted_Host           : constant String := "api.sawabona.dev";
   Hosted_Kid            : constant String := "ed25519-catalog-1";
   Hosted_Algorithm      : constant String := "Ed25519";
   Hosted_Public_Key_B64 : constant String :=
     "wgojmtGrKj6wPEg6f+edNf2Ughlc+gJ2hC0f0mi5PDo=";

   --  Signing posture (maps onto the C SDK's `require_signed` int). Signed
   --  entitlements are required everywhere, not only in production:
   --    Auto             (0)  required (the default);
   --    Required         (1)  required;
   --    Unsigned_Allowed (-1) DEV-ONLY opt-out, the same as
   --                          Allow_Unsigned_Fallback, and refused like it
   --                          when SAWABONA_ENVIRONMENT is production, prod or
   --                          staging.
   type Signing_Requirement is (Auto, Required, Unsigned_Allowed);

   --  Construction options; defaults match the other SDKs.
   type Config is record
      Server_URL          : Unbounded_String;                              --  required
      License_Key         : Unbounded_String;                              --  required
      Product_Slug        : Unbounded_String;                              --  required
      Cache_Dir           : Unbounded_String := Null_Unbounded_String;     --  empty => default
      Offline_Grace_Hours : Integer := 72;
      Retry_Attempts      : Integer := 3;
      Timeout_Seconds     : Integer := 10;
      --  Pinned Ed25519 trust anchors for verifying the signed entitlement:
      --  parallel vectors, Trusted_Kids (I) maps to Trusted_Pubkeys (I)
      --  (base64 32-byte public key). Pin current + next for rotation; embed
      --  them in the build, never fetch them at run time. Not needed for the
      --  hosted engine: for Hosted_Host the client already trusts Hosted_Kid,
      --  and pins are merged with it. A self-hosted engine publishes its key
      --  at GET /api/v1/catalog/public-key.
      --
      --  Signed entitlements are required by default: an answer with no
      --  signed entitlement, or one that does not verify, raises
      --  License_Invalid, and a client with no trust anchor (not the hosted
      --  engine, nothing pinned) makes Create raise Sawabona_Error unless
      --  Allow_Unsigned_Fallback is set.
      Trusted_Kids            : String_Vector;
      Trusted_Pubkeys         : String_Vector;
      --  DEV-ONLY: accept an online answer with no signed entitlement (its JWT
      --  claims are read, trusting TLS alone), and build a client with no
      --  trust anchor. ONLINE-only — it NEVER authorizes an unsigned offline
      --  cache. Default False. Refused (Create raises Sawabona_Error) when
      --  SAWABONA_ENVIRONMENT is production, prod or staging.
      Allow_Unsigned_Fallback : Boolean := False;
      --  Signing posture (see Signing_Requirement). Default Auto (required).
      Require_Signed          : Signing_Requirement := Auto;
      --  DEV-ONLY escape hatch: when True, permit serving an UNSIGNED
      --  (non-verified) offline cache. Distinct from Allow_Unsigned_Fallback
      --  (which is online-only): this NEVER relaxes the online path, and the
      --  online flag NEVER authorizes an unsigned offline cache. Nothing
      --  has verified such a token, so its own expiry still applies: a cached
      --  token that has expired, or cannot be decoded, is refused. Refused
      --  when SAWABONA_ENVIRONMENT is production, prod or staging (Create
      --  raises Sawabona_Error) — an unsigned offline cache is forgeable at
      --  rest. Pin an Ed25519 key for verified offline tokens
      --  instead. Default False.
      Allow_Insecure_Offline_Cache : Boolean := False;
      --  DEV-ONLY: accept an "http://" Server_URL. Loopback addresses ONLY, and
      --  Create raises Sawabona_Error whenever SAWABONA_ENVIRONMENT is
      --  production, prod or staging. Without it an "http://" URL is refused — the licence key
      --  travels in the request body of every challenge and validate, so plain
      --  HTTP hands it to anyone on the path. Default False.
      Allow_Insecure_Http : Boolean := False;
   end record;

   type Validation is record
      Valid        : Boolean := False;
      Status       : Unbounded_String;   --  "success" | "cache_fallback"
      Token        : Unbounded_String;
      Features     : String_Vector;
      Source       : Unbounded_String;   --  "online" | "cache_fallback"
      Plan         : Unbounded_String;   --  plan SLUG ("app_pro")
      --  Commercial LEVEL ("tier0".."tier3"). Every product's plan at a given
      --  rank shares one tier, so the level alone cannot identify a plan. Empty
      --  means UNKNOWN, never a level inferred from the slug.
      Tier         : Unbounded_String;
      Plan_Name    : Unbounded_String;
      Device_Count : Long_Integer := -1;
      Device_Limit : Long_Integer := -1;
   end record;

   function Has_Feature (V : Validation; Feature : String) return Boolean;

   type Usage is record
      Status        : Unbounded_String;  --  "ok" | "offline" | server status
      Message       : Unbounded_String;
      Current_Usage : Long_Integer := -1;
      Usage_Limit   : Long_Integer := -1;
   end record;

   function Is_Offline (U : Usage) return Boolean;

   --  Verify an Ed25519 signed-entitlement envelope (JSON) against pinned
   --  public keys (parallel vectors Kids (I) -> Pubkeys_B64 (I), base64
   --  32-byte key). Returns the verified claims as a JSON string on success;
   --  raises License_Invalid on ANY failure (bad signature, unknown kid,
   --  expired, schema/kid/token_type mismatch, malformed). Now_Unix is unix
   --  seconds; enforces the nbf/exp window. The Client applies this
   --  automatically with its trust anchors — this is for standalone
   --  verification (e.g. of a cached or out-of-band envelope).
   function Verify_Entitlement
     (Envelope_JSON : String;
      Kids          : String_Vector;
      Pubkeys_B64   : String_Vector;
      Now_Unix      : Long_Integer) return String;

   --  ---- Offline licence token (no network) -------------------------------
   --
   --  A machine with no network gets its licence as a file: the offline token
   --  the engine issues to POST /api/v1/licenses/{id}/offline-token (the
   --  vendor's operator) or POST /api/v1/licenses/self/offline-token (the
   --  holder, where the plan allows). Verify_Offline_Token reads it with
   --  nothing but the bytes, the pinned keys and the clock: no Client, no
   --  connection. It runs the C SDK's sawabona_verify_offline_token, so the
   --  checks, their order and the codes are every other Sawabona SDK's; every
   --  SDK is held to the engine's Known-Answer Test,
   --  sawabona/docs/security/offline_token_kat.json.

   --  The stable refusal codes, in the order the checks run. Never reworded.
   Offline_Token_Unreadable        : constant String := "offline_token_unreadable";
   Offline_Token_Unknown_Key       : constant String := "offline_token_unknown_key";
   Offline_Token_Signature_Invalid : constant String := "offline_token_signature_invalid";
   Offline_Token_Unsupported       : constant String := "offline_token_unsupported";
   Offline_Token_Wrong_Product     : constant String := "offline_token_wrong_product";
   Offline_Token_Not_Yet_Valid     : constant String := "offline_token_not_yet_valid";
   Offline_Token_Expired           : constant String := "offline_token_expired";

   --  The verified payload. Times are unix seconds.
   type Offline_Licence is record
      Kid              : Unbounded_String;   --  the key that signed it
      License_Id       : Unbounded_String;
      License_Key_Hash : Unbounded_String;   --  SHA-256 hex of the licence key
      Tenant_Id        : Unbounded_String;
      Product_Slug     : Unbounded_String;
      Plan_Slug        : Unbounded_String;
      Tier             : Unbounded_String;
      Issued_At        : Long_Long_Integer := 0;
      Expires_At       : Long_Long_Integer := 0;
      --  What of the product the licence covers, in the vendor's words. When
      --  Has_Scope is False it covers all of it; the product decides what a
      --  word opens.
      Has_Scope        : Boolean := False;
      Scope            : String_Vector;
      --  The vendor's own entries. Empty when the token carries none.
      Metadata         : String_Map;
      --  How many of the product the licence counts (seats, machines), at
      --  least 1. When Has_Quantity is False it counts none.
      Has_Quantity     : Boolean := False;
      Quantity         : Interfaces.Integer_32 := 0;
      --  How many machines the licence may run on: the engine's "Max
      --  activations", signed for a licence that counts machines, at least 1.
      --  When Has_Max_Activations is False the token states no ceiling, as
      --  every token issued before the field did. The SDK counts nothing
      --  against it; the product does.
      Has_Max_Activations : Boolean := False;
      Max_Activations     : Interfaces.Integer_32 := 0;
   end record;

   --  Verify an offline token and return its payload.
   --
   --  Envelope is the file's bytes. Kids (I) names Pubkeys_B64 (I), a base64
   --  32-byte Ed25519 key, passed in code: never read the keys from a file or
   --  the environment the holder controls, and never fetch them, because a key
   --  the program obtains at run time is no anchor on a machine its holder
   --  owns. Product_Slug is the product this build is; Now_Unix the current
   --  time, unix seconds.
   --
   --  Raises Offline_Token_Refused with the first check that fails. Raises
   --  Sawabona_Error for a caller mistake, before any token is read: a pinned
   --  key that is not 32 bytes of base64, or vectors of different lengths.
   function Verify_Offline_Token
     (Envelope     : String;
      Kids         : String_Vector;
      Pubkeys_B64  : String_Vector;
      Product_Slug : String;
      Now_Unix     : Long_Long_Integer) return Offline_Licence;

   --  Read the licence object the C library's verifier writes. Public only so
   --  it can be tested: a key it does not know is skipped whatever its type,
   --  so a C library that adds a key never breaks this facade. Raises
   --  Sawabona_Error on text it cannot read.
   function Read_Licence_JSON (Licence_S : String) return Offline_Licence;

   --  Raised by Verify_Offline_Token on a refused token. As for
   --  License_Invalid, the message begins with the refusal code, then ": ",
   --  then the sentence; Refusal_Code (Exception_Message (E)) returns the code,
   --  always one of the seven Offline_Token_* constants above.
   Offline_Token_Refused : exception;

   --  Raised on transport/server/protocol failures.
   Sawabona_Error : exception;
   --  Raised on an authoritative rejection (HTTP 400/401/403/404). Not
   --  retryable. Before it is raised the client drops the licence, as
   --  Invalidate_Cache does: features first, then the cache files. After a
   --  refusal Has_Feature is False and the client reads no cache until an
   --  online validation succeeds. A file left on disk is reported by
   --  Cache_Cleanup_Error.
   --
   --  **The message begins with the engine's refusal code, then ": ", then the
   --  sentence.** The engine's five licence refusals are `license_expired`,
   --  `license_revoked`, `license_suspended`, `license_pending_activation` and
   --  `license_not_found`, and FOUR OF THEM ANSWER HTTP 400 — so the status
   --  alone cannot tell "renew this licence" from "acknowledge the replacement
   --  key, which is one call".
   --
   --  An Ada exception occurrence carries a string and nothing else, so the
   --  code travels in the message. That is why the shape is fixed and
   --  documented, and why Refusal_Code below is part of this package: a caller
   --  must never hand-roll the split, and the code is never reworded once
   --  published while the sentence is free to change.
   --
   --  When the refusal did not arrive in the engine's envelope the message is
   --  the sentence alone and Refusal_Code returns "". Absent, not unknown.
   License_Invalid : exception;

   --  The stable code out of a License_Invalid message; "" when there is none.
   --
   --  Pure: pass Ada.Exceptions.Exception_Message (E). Nothing is stored on the
   --  client, so this is safe on any task and at any later time.
   function Refusal_Code (Message : String) return String;

   type Client is limited private;

   --  Raises Sawabona_Error when the C SDK refuses the configuration: a server
   --  URL the licence key must not be sent to, a client with no trust anchor
   --  and no development opt-in, or any development opt-in
   --  (Allow_Unsigned_Fallback, Require_Signed = Unsigned_Allowed,
   --  Allow_Insecure_Offline_Cache, Allow_Insecure_Http) while
   --  SAWABONA_ENVIRONMENT (trimmed, any case) is production, prod or staging
   --  — the only variable read for it.
   procedure Create (C : in out Client; Cfg : Config);
   procedure Close (C : in out Client);

   --  True when the client verifies entitlements signed under Kid: a pinned
   --  key, or Hosted_Kid for the hosted engine.
   function Trusts_Kid (C : Client; Kid : String) return Boolean;

   function Validate (C : Client) return Validation;
   function Track_Usage
     (C : Client; Event_Type : String; Quantity : Long_Integer := 1;
      Metadata_JSON : String := "") return Usage;
   --  Optimistic local pre-check, not the engine's answer: the signed monthly
   --  limit against the usage this client buffered offline and has not sent
   --  yet. It does not see what the engine already counted this period, so it
   --  can return True for an event the engine then refuses on Track_Usage,
   --  which is the decision. Use it to skip work that is certainly over the
   --  limit, never to prove there is room.
   function Check_Quota
     (C : Client; Event_Type : String; Quantity : Long_Integer := 1) return Boolean;
   function Has_Feature (C : Client; Feature : String) return Boolean;

   --  Drop the licence: the held features first, then the cached token and
   --  usage spool on disk. The cache stays unusable to this client until an
   --  online validation succeeds. Raises Sawabona_Error when a file could not
   --  be removed — the licence is dropped either way, and the reason is on
   --  Cache_Cleanup_Error.
   procedure Invalidate_Cache (C : Client);

   --  Why the cached licence files of the last refusal were not removed; ""
   --  when they were. Set by Invalidate_Cache, and by Validate when it refuses
   --  (License_Invalid, or a cached entitlement it would not serve); reset at
   --  the start of each Validate. The refusal is still what is raised: this
   --  never replaces it. The client already grants nothing from those files;
   --  they are worth reporting because another process, or the next start,
   --  could still find them.
   function Cache_Cleanup_Error (C : Client) return String;

private
   --  C struct mirror of `sawabona_config` (Convention => C). It lives in the
   --  private part — NOT the public API — so both the C-facing body and the
   --  test-only child package Sawabona.Abi_Assertions (which asserts this mirror
   --  still matches the C header byte-for-byte) can see it, without leaking it to
   --  SDK consumers. The two tail ints MUST mirror the tail of sawabona_config
   --  exactly — require_signed immediately after allow_unsigned_fallback, and
   --  allow_insecure_offline_cache as the LAST member. Omitting them made
   --  sawabona_client_new read past this record into adjacent Ada memory
   --  (undefined require_signed / insecure-offline-cache values reaching C).
   --  Sawabona.Abi_Assertions.Layout_Ok keeps the offsets in lock-step with C.
   type C_Config is record
      Server_URL          : Interfaces.C.Strings.chars_ptr;
      License_Key         : Interfaces.C.Strings.chars_ptr;
      Product_Slug        : Interfaces.C.Strings.chars_ptr;
      Tenant_Id           : Interfaces.C.Strings.chars_ptr;
      Cache_Dir           : Interfaces.C.Strings.chars_ptr;
      Offline_Grace_Hours : Interfaces.C.int;
      Retry_Attempts      : Interfaces.C.int;
      Timeout_Seconds     : Interfaces.C.int;
      Enable_Telemetry    : Interfaces.C.int;
      --  const char *const *  /  const char *const *  /  size_t  /  int
      Trusted_Kids                 : System.Address;
      Trusted_Pubkeys_B64          : System.Address;
      Trusted_Keys_Count           : Interfaces.C.size_t;
      Allow_Unsigned_Fallback      : Interfaces.C.int;
      Require_Signed               : Interfaces.C.int;
      Allow_Insecure_Offline_Cache : Interfaces.C.int;
      --  Appended after allow_insecure_offline_cache, exactly as in
      --  sawabona.h: the C header is the order, and this record follows it.
      Allow_Insecure_Http          : Interfaces.C.int;
   end record with Convention => C;

   type chars_ptr_array is
     array (Interfaces.C.size_t range <>) of aliased Interfaces.C.Strings.chars_ptr;
   package CP is new Interfaces.C.Pointers
     (Interfaces.C.size_t, Interfaces.C.Strings.chars_ptr, chars_ptr_array,
      Interfaces.C.Strings.Null_Ptr);

   --  C struct mirror of `sawabona_validation`, in the private part for the
   --  same reason as C_Config: so Sawabona.Abi_Assertions can hold it to the C
   --  header. This one is read back FROM C rather than passed to it, so drift
   --  does not crash — it makes fields silently decode as each other's values.
   type C_Validation is record
      Valid        : Interfaces.C.int;
      Status       : Interfaces.C.Strings.chars_ptr;
      Token        : Interfaces.C.Strings.chars_ptr;
      Features     : CP.Pointer;
      Features_Len : Interfaces.C.size_t;
      Source       : Interfaces.C.Strings.chars_ptr;
      Plan         : Interfaces.C.Strings.chars_ptr;
      --  Position matters: `tier` sits between `plan` and `plan_name` in
      --  sawabona.h. Appending it at the end instead would compile, link, and
      --  quietly shift every following field.
      Tier         : Interfaces.C.Strings.chars_ptr;
      Plan_Name    : Interfaces.C.Strings.chars_ptr;
      Device_Count : Interfaces.C.long;
      Device_Limit : Interfaces.C.long;
      --  Set only on SDK_ERR_INVALID. Last in sawabona.h, and last here: the
      --  warning above cuts both ways, and appending at the end is the one
      --  place a new field costs nothing.
      Refusal_Reason : Interfaces.C.Strings.chars_ptr;
      Refusal_Status : Interfaces.C.long;
   end record with Convention => C;

   type Client is limited record
      --  Opaque handle to the C SDK's sawabona_client. Feature/cache state lives
      --  on the C side; Has_Feature delegates to it.
      Handle : System.Address := System.Null_Address;
   end record;
end Sawabona;
