--  Verifiable offline tests for the Ada SDK: KAT proof parity through the C ABI
--  plus the offline-safe client paths. The networked flow is integration-tested.

with Ada.Text_IO;        use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Environment_Variables;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Strings.Fixed;
with Interfaces;
with Sawabona;
with Sawabona.Abi_Assertions;
with Sawabona_Proof_FFI;

procedure Test_Kat is

   Expected_KAT_GPV_Hex : constant String :=
     "433b67c2c12e1d10ec6851de975731af7b5dd74e525c2428257b0a9ef9ddad9e";

   Fails : Natural := 0;

   procedure Check (Cond : Boolean; Msg : String) is
   begin
      if Cond then
         Put_Line ("  ok: " & Msg);
      else
         Put_Line ("  FAIL: " & Msg);
         Fails := Fails + 1;
      end if;
   end Check;

   --  Minimal standard-base64 decode (the Ada stdlib has none).
   function B64_Decode (S : String) return String is
      function Val (C : Character) return Integer is
      begin
         case C is
            when 'A' .. 'Z' => return Character'Pos (C) - Character'Pos ('A');
            when 'a' .. 'z' => return Character'Pos (C) - Character'Pos ('a') + 26;
            when '0' .. '9' => return Character'Pos (C) - Character'Pos ('0') + 52;
            when '+'        => return 62;
            when '/'        => return 63;
            when others     => return -1;
         end case;
      end Val;
      Result : String (1 .. S'Length);
      N   : Natural := 0;
      Acc : Integer := 0;
      Bits : Integer := 0;
   begin
      for I in S'Range loop
         exit when S (I) = '=';
         declare
            V : constant Integer := Val (S (I));
         begin
            if V >= 0 then
               Acc := Acc * 64 + V;
               Bits := Bits + 6;
               if Bits >= 8 then
                  Bits := Bits - 8;
                  N := N + 1;
                  Result (N) := Character'Val ((Acc / (2 ** Bits)) mod 256);
                  Acc := Acc mod (2 ** Bits);  --  keep only the unconsumed bits
               end if;
            end if;
         end;
      end loop;
      return Result (1 .. N);
   end B64_Decode;

   function To_Hex (S : String) return String is
      Hex : constant String := "0123456789abcdef";
      R   : String (1 .. S'Length * 2);
   begin
      for I in S'Range loop
         declare
            B : constant Integer := Character'Pos (S (I));
            J : constant Natural := (I - S'First) * 2 + 1;
         begin
            R (J)     := Hex (B / 16 + 1);
            R (J + 1) := Hex (B mod 16 + 1);
         end;
      end loop;
      return R;
   end To_Hex;

   Proof_B64, GPV_B64 : Unbounded_String;

begin
   Put_Line ("sawabona-sdk-ada tests:");

   --  KAT
   Sawabona_Proof_FFI.Compute_Proof
     (License_Key  => "SAW-KAT-FIXED-KEY",
      Device_Hash  => "kat-device-hash",
      Challenge_Id => "chal_kat0000000001",
      Seed         => Interfaces.Unsigned_64 (7_654_321),
      Ops_JSON     => "[{""op_type"":""rotate"",""params"":{""angle"":180}}]",
      Require_GPV  => True,
      Proof_B64    => Proof_B64,
      GPV_B64      => GPV_B64);
   Check (To_Hex (B64_Decode (To_String (GPV_B64))) = Expected_KAT_GPV_Hex,
          "KAT GPV proof matches golden vector");

   --  requireGpv = False => no GPV
   Sawabona_Proof_FFI.Compute_Proof
     (License_Key  => "SAW-KAT-FIXED-KEY",
      Device_Hash  => "kat-device-hash",
      Challenge_Id => "chal_kat0000000001",
      Seed         => Interfaces.Unsigned_64 (7_654_321),
      Ops_JSON     => "[{""op_type"":""rotate"",""params"":{""angle"":180}}]",
      Require_GPV  => False,
      Proof_B64    => Proof_B64,
      GPV_B64      => GPV_B64);
   Check (Length (Proof_B64) > 0 and then Length (GPV_B64) = 0,
          "no GPV when Require_GPV is False");

   --  signed entitlement KAT (cross-impl parity anchor) — same envelope +
   --  public key the engine and every other SDK verify
   --  (see ../sawabona/docs/security/entitlement_kat.json).
   declare
      KAT_Pub : constant String := "UlmFeg3G/WkRNYbN+1AuEgBda/wzJ021ciusAjNYkKE=";
      KAT_Kid : constant String := "ed25519-catalog-1";
      KAT_Env : constant String :=
        "{""schema_version"":1,""kid"":""ed25519-catalog-1"",""payload_b64"":"""
        & "eyJzY2hlbWFfdmVyc2lvbiI6MSwidG9rZW5fdHlwZSI6ImVudGl0bGVtZW50X3YxIiwia2lk"
        & "IjoiZWQyNTUxOS1jYXRhbG9nLTEiLCJsaWNlbnNlX2lkIjoiMTExMTExMTEtMTExMS0xMTEx"
        & "LTExMTEtMTExMTExMTExMTExIiwidGVuYW50X2lkIjoidGVuYW50LWFiYyIsInByb2R1Y3Rf"
        & "c2x1ZyI6IndpZGdldCIsInBsYW4iOiJoYXJtb255IiwicGxhbl9uYW1lIjoiSGFybW9ueSIs"
        & "ImZlYXR1cmVzIjpbImhhcm1vbnkiXSwiZGV2aWNlX2hhc2giOiJkZXZpY2UtaGFzaC14eXoi"
        & "LCJjaGFsbGVuZ2Vfbm9uY2UiOiJjaGFsbGVuZ2UtMTIzIiwianRpIjoianRpLTAwMDEiLCJp"
        & "YXQiOjE3ODEyNTg0MDAsIm5iZiI6MTc4MTI1ODQwMCwiZXhwIjoxNzgxNDMxMjAwfQ=="""
        & ",""signature"":"""
        & "DFLcY+1xz7AvafUgl4+L1b7FT4Fk4nSge4huX61HC7OTPzg9bbNIBVQiK4x2rv09KxtdHBs"
        & "7ulPEQc8wAxfFBQ==""}";
      KAT_Iat : constant Long_Integer := 1781258400;
      KAT_Exp : constant Long_Integer := 1781431200;
      KAT_Now : constant Long_Integer := KAT_Iat + 3600;

      function Denied (Env, Kid, Pub : String; Now : Long_Integer) return Boolean is
         Ks, Ps : Sawabona.String_Vector;
      begin
         Ks.Append (Kid);
         Ps.Append (Pub);
         declare
            Dummy : constant String := Sawabona.Verify_Entitlement (Env, Ks, Ps, Now);
         begin
            pragma Unreferenced (Dummy);
            return False;
         end;
      exception
         when Sawabona.License_Invalid => return True;
      end Denied;

      Ks, Ps : Sawabona.String_Vector;
   begin
      Ks.Append (KAT_Kid);
      Ps.Append (KAT_Pub);
      declare
         Claims : constant String := Sawabona.Verify_Entitlement (KAT_Env, Ks, Ps, KAT_Now);
         use Ada.Strings.Fixed;
      begin
         Check (Index (Claims, "11111111-1111-1111-1111-111111111111") > 0
                and then Index (Claims, """plan"":""harmony""") > 0
                and then Index (Claims, "device-hash-xyz") > 0,
                "entitlement KAT verifies and recovers claims");
      end;

      Check (Denied (KAT_Env, KAT_Kid, "iojj3XQJ8ZX9UtstPLpdcspnCb8dlBIb83SIAbQPb1w=", KAT_Now),
             "entitlement wrong key denied");
      Check (Denied (KAT_Env, "other-kid", KAT_Pub, KAT_Now), "entitlement unknown kid denied");
      Check (Denied (KAT_Env, KAT_Kid, KAT_Pub, KAT_Exp + 1), "entitlement expired denied");
      Check (Denied (KAT_Env, KAT_Kid, KAT_Pub, KAT_Iat - 1), "entitlement not-yet-valid denied");

      declare
         Tampered : String := KAT_Env;
         P : constant Natural := Ada.Strings.Fixed.Index (KAT_Env, "eyJ");
      begin
         if P > 0 then
            Tampered (P + 10) := (if KAT_Env (P + 10) = 'B' then 'A' else 'B');
         end if;
         Check (Denied (Tampered, KAT_Kid, KAT_Pub, KAT_Now), "entitlement tampered payload denied");
      end;
   end;

   --  bad config raises
   declare
      Bad : Sawabona.Client;
      Cfg : Sawabona.Config;  --  empty required fields
      Threw : Boolean := False;
   begin
      begin
         Sawabona.Create (Bad, Cfg);
      exception
         when Sawabona.Sawabona_Error => Threw := True;
      end;
      Check (Threw, "bad config raises Sawabona_Error");
   end;

   --  offline client: no cache => quota denied, no features
   declare
      C   : Sawabona.Client;
      Cfg : Sawabona.Config;
   begin
      Cfg.Server_URL   := To_Unbounded_String ("http://localhost:9/");
      Cfg.License_Key  := To_Unbounded_String ("TEST-LICENSE-KEY");
      Cfg.Allow_Insecure_Http := True;  --  a loopback test engine
      Cfg.Allow_Unsigned_Fallback := True;  --  and no trust anchor for it
      Cfg.Product_Slug := To_Unbounded_String ("demo");
      Cfg.Cache_Dir    := To_Unbounded_String ("/tmp/sawabona-ada-test-cache");
      Sawabona.Create (C, Cfg);
      Check (not Sawabona.Check_Quota (C, "api_call", 1), "no cache => quota denied");
      Check (not Sawabona.Has_Feature (C, "anything"), "no validation => no features");

      --  offline-usage replay is owned by the C layer (take-and-clear + replay
      --  + rebuffer in sawabona_track_usage). Ada delegates through FFI and so
      --  inherits it — no Ada-side offline buffer. Confirm the delegated call
      --  returns without raising and reports the offline outcome (server:9 is
      --  unreachable, so the delta is recorded locally by the C SDK).
      declare
         U : constant Sawabona.Usage := Sawabona.Track_Usage (C, "api_call", 1);
      begin
         Check (Sawabona.Is_Offline (U),
                "track_usage offline delta handled by the C layer (replay inherited)");
      end;
      Sawabona.Close (C);
   end;

   --  ABI conformance: the Ada C_Config mirror must match the C sawabona_config
   --  struct byte-for-byte (size + field offsets). Fails if the mirror drifts.
   --  Driven by the TEST-ONLY child Sawabona.Abi_Assertions (imports the probe
   --  symbols from test/abi_probe.c) so the production package stays symbol-clean.
   Check (Sawabona.Abi_Assertions.Layout_Ok,
          "C_Config ABI matches C sawabona_config (size + offsets)");

   --  Same guard for the struct read back FROM C. Drift here does not crash:
   --  it makes fields decode as each other's values (plan_name returning the
   --  tier) with no diagnostic at all.
   Check (Sawabona.Abi_Assertions.Validation_Layout_Ok,
          "C_Validation ABI matches C sawabona_validation (size + offsets)");

   --  Trust anchors and the signing posture. Signed entitlements are
   --  required by default, everywhere; the hosted engine's key is embedded and
   --  trusted for its host only; every development opt-in is refused when
   --  SAWABONA_ENVIRONMENT says production. Nothing networks: only
   --  construction is exercised.
   declare
      Other_Kid : constant String := "ed25519-self-hosted-1";
      Other_Key : constant String := "UlmFeg3G/WkRNYbN+1AuEgBda/wzJ021ciusAjNYkKE=";

      function Config_For (URL : String; Pin : Boolean) return Sawabona.Config is
         Cfg : Sawabona.Config;
      begin
         Cfg.Server_URL   := To_Unbounded_String (URL);
         Cfg.License_Key  := To_Unbounded_String ("TEST-LICENSE-KEY");
         Cfg.Product_Slug := To_Unbounded_String ("demo");
         Cfg.Cache_Dir    := To_Unbounded_String ("/tmp/sawabona-ada-test-cache");
         if Pin then
            Cfg.Trusted_Kids.Append (Other_Kid);
            Cfg.Trusted_Pubkeys.Append (Other_Key);
         end if;
         return Cfg;
      end Config_For;

      function Constructs (Req      : Sawabona.Signing_Requirement := Sawabona.Auto;
                           Fbk      : Boolean := False;
                           Insecure : Boolean := False;
                           Pin      : Boolean := False;
                           Http     : Boolean := False;
                           URL      : String := "https://localhost:9/") return Boolean is
         C   : Sawabona.Client;
         Cfg : Sawabona.Config :=
           Config_For ((if Http then "http://127.0.0.1:9/" else URL), Pin);
      begin
         Cfg.Require_Signed := Req;
         Cfg.Allow_Unsigned_Fallback := Fbk;
         Cfg.Allow_Insecure_Offline_Cache := Insecure;
         Cfg.Allow_Insecure_Http := Http;
         Sawabona.Create (C, Cfg);
         Sawabona.Close (C);
         return True;
      exception
         when Sawabona.Sawabona_Error => return False;
      end Constructs;

      function Trusts (URL : String; Pin : Boolean; Kid : String) return Boolean is
         C : Sawabona.Client;
         R : Boolean;
      begin
         Sawabona.Create (C, Config_For (URL, Pin));
         R := Sawabona.Trusts_Kid (C, Kid);
         Sawabona.Close (C);
         return R;
      exception
         when Sawabona.Sawabona_Error => return False;
      end Trusts;

      type Value_List is array (Positive range <>) of Unbounded_String;
      Production_Values : constant Value_List :=
        (To_Unbounded_String ("production"), To_Unbounded_String ("prod"),
         To_Unbounded_String ("staging"), To_Unbounded_String ("  Staging "));
   begin
      Ada.Environment_Variables.Clear ("SAWABONA_ENVIRONMENT");
      Ada.Environment_Variables.Clear ("ENVIRONMENT");

      Check (Sawabona.Hosted_Host = "api.sawabona.dev"
               and then Sawabona.Hosted_Kid = "ed25519-catalog-1"
               and then Sawabona.Hosted_Public_Key_B64
                          = "wgojmtGrKj6wPEg6f+edNf2Ughlc+gJ2hC0f0mi5PDo=",
             "the embedded anchor is the canonical one");

      Check (not Constructs,
             "no trust anchor and no opt-in is refused (Require_Signed=Auto)");
      Check (not Constructs (Sawabona.Required),
             "Require_Signed=Required without a trust anchor is refused");
      Check (Constructs (Sawabona.Required, Fbk => True),
             "Allow_Unsigned_Fallback builds without an anchor outside production");
      Check (Constructs (Sawabona.Unsigned_Allowed),
             "Require_Signed=Unsigned_Allowed builds outside production");
      Check (Constructs (Pin => True), "a pinned client builds");
      Check (Constructs (Pin => True, Insecure => True),
             "Allow_Insecure_Offline_Cache builds outside production");
      Check (Constructs (Pin => True, Http => True),
             "Allow_Insecure_Http builds outside production");

      Check (Trusts ("https://api.sawabona.dev", False, Sawabona.Hosted_Kid),
             "the hosted engine needs no pin and trusts its kid");
      Check (Trusts ("https://API.Sawabona.DEV/", False, Sawabona.Hosted_Kid),
             "the hosted host matches whatever its case");
      Check (not Trusts ("https://api.sawabona.dev.evil.example", True, Sawabona.Hosted_Kid)
               and then Trusts ("https://api.sawabona.dev.evil.example", True, Other_Kid),
             "another host gets its pin and not the hosted key");
      Check (Trusts ("https://api.sawabona.dev", True, Other_Kid)
               and then Trusts ("https://api.sawabona.dev", True, Sawabona.Hosted_Kid),
             "a pin is merged with the hosted anchor");

      for V of Production_Values loop
         Ada.Environment_Variables.Set ("SAWABONA_ENVIRONMENT", To_String (V));
         declare
            Where : constant String :=
              " with SAWABONA_ENVIRONMENT='" & To_String (V) & "'";
         begin
            Check (not Constructs (Pin => True, Fbk => True),
                   "Allow_Unsigned_Fallback is refused" & Where);
            Check (not Constructs (Sawabona.Unsigned_Allowed, Pin => True),
                   "Require_Signed=Unsigned_Allowed is refused" & Where);
            Check (not Constructs (Pin => True, Insecure => True),
                   "Allow_Insecure_Offline_Cache is refused" & Where);
            Check (not Constructs (Pin => True, Http => True),
                   "Allow_Insecure_Http is refused" & Where);
            Check (Constructs (Pin => True), "a strict pinned client builds" & Where);
            Check (Constructs (URL => "https://api.sawabona.dev"),
                   "a strict hosted client builds" & Where);
         end;
      end loop;
      Ada.Environment_Variables.Clear ("SAWABONA_ENVIRONMENT");

      --  ENVIRONMENT is not read, and an empty SAWABONA_ENVIRONMENT is unset.
      Ada.Environment_Variables.Set ("ENVIRONMENT", "production");
      Check (Constructs (Sawabona.Unsigned_Allowed, Insecure => True)
               and then Constructs (Pin => True, Http => True),
             "ENVIRONMENT=production means nothing");
      Ada.Environment_Variables.Clear ("ENVIRONMENT");
      Ada.Environment_Variables.Set ("SAWABONA_ENVIRONMENT", "");
      Check (Constructs (Fbk => True),
             "an empty SAWABONA_ENVIRONMENT is not production");
      Ada.Environment_Variables.Clear ("SAWABONA_ENVIRONMENT");
   end;

   if Fails > 0 then
      Put_Line ("FAILED (" & Natural'Image (Fails) & " )");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("all passed");
   end if;
end Test_Kat;
