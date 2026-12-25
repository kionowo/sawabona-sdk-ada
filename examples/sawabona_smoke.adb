--  A consumer's first program against an extracted sawabona-sdk-ada archive.
--  The release workflow builds it with the README's gprbuild command, from a
--  clean directory, and runs it.
--
--  It needs no network and no licence. It checks known answers:
--    - the proof kernel's golden GPV proof, the vector the Rust, Python and
--      TypeScript SDKs pin (Sawabona_Proof_FFI, libsawabona_proof_ffi);
--    - the signed-entitlement KAT every SDK verifies, through this package
--      and the C SDK under it (Sawabona, libsawabona);
--    - a client for the hosted engine constructs and, with no licence cached,
--      grants nothing.
--
--     GPR_PROJECT_PATH=<archive> gprbuild -P smoke.gpr && ./obj/sawabona_smoke

with Ada.Command_Line;
with Ada.Directories;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Interfaces;
with Sawabona;
with Sawabona_Proof_FFI;

procedure Sawabona_Smoke is

   KAT_GPV_Hex : constant String :=
     "433b67c2c12e1d10ec6851de975731af7b5dd74e525c2428257b0a9ef9ddad9e";

   --  sawabona/docs/security/entitlement_kat.json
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
   KAT_Now : constant Long_Integer := 1781258400 + 3600;

   Failures : Natural := 0;

   procedure Check (OK : Boolean; What : String) is
   begin
      Put_Line ((if OK then "ok   " else "FAIL ") & What);
      if not OK then
         Failures := Failures + 1;
      end if;
   end Check;

   --  Standard base64 -> lowercase hex.
   function B64_To_Hex (S : String) return String is
      Alphabet : constant String :=
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
      Digits_16 : constant String := "0123456789abcdef";
      Result : Unbounded_String;
      Acc    : Natural := 0;
      Bits   : Natural := 0;
   begin
      for C of S loop
         exit when C = '=';
         declare
            V : constant Natural := Ada.Strings.Fixed.Index (Alphabet, (1 => C));
         begin
            if V = 0 then
               return "";
            end if;
            Acc := (Acc * 64 + (V - 1)) mod 65_536;
            Bits := Bits + 6;
            if Bits >= 8 then
               Bits := Bits - 8;
               declare
                  B : constant Natural := (Acc / 2 ** Bits) mod 256;
               begin
                  Append (Result, Digits_16 (B / 16 + 1));
                  Append (Result, Digits_16 (B mod 16 + 1));
               end;
            end if;
         end;
      end loop;
      return To_String (Result);
   end B64_To_Hex;

   Proof_B64, GPV_B64 : Unbounded_String;

begin
   --  1. The kernel.
   Sawabona_Proof_FFI.Compute_Proof
     (License_Key  => "SAW-KAT-FIXED-KEY",
      Device_Hash  => "kat-device-hash",
      Challenge_Id => "chal_kat0000000001",
      Seed         => Interfaces.Unsigned_64 (7_654_321),
      Ops_JSON     => "[{""op_type"":""rotate"",""params"":{""angle"":180}}]",
      Require_GPV  => True,
      Proof_B64    => Proof_B64,
      GPV_B64      => GPV_B64);
   Check (B64_To_Hex (To_String (GPV_B64)) = KAT_GPV_Hex,
          "GPV proof matches the golden KAT vector");

   --  2. The package verifies the signed-entitlement KAT.
   declare
      Kids, Keys : Sawabona.String_Vector;
   begin
      Kids.Append (KAT_Kid);
      Keys.Append (KAT_Pub);
      declare
         Claims : constant String :=
           Sawabona.Verify_Entitlement (KAT_Env, Kids, Keys, KAT_Now);
      begin
         Check (Ada.Strings.Fixed.Index (Claims, """plan"":""harmony""") > 0,
                "entitlement KAT verifies and recovers its claims");
      end;
   exception
      when Sawabona.License_Invalid | Sawabona.Sawabona_Error =>
         Check (False, "entitlement KAT verifies and recovers its claims");
   end;

   --  3. A client for the hosted engine: its key is built in.
   declare
      Dir : constant String := "/tmp/sawabona-ada-smoke";
      C   : Sawabona.Client;
      Cfg : Sawabona.Config;
   begin
      Ada.Directories.Create_Path (Dir);
      Cfg.Server_URL   := To_Unbounded_String ("https://api.sawabona.dev");
      Cfg.License_Key  := To_Unbounded_String ("saw_smoke");
      Cfg.Product_Slug := To_Unbounded_String ("smoke");
      Cfg.Cache_Dir    := To_Unbounded_String (Dir);
      Sawabona.Create (C, Cfg);
      Check (True, "a client for the hosted engine constructs");
      Check (Sawabona.Trusts_Kid (C, Sawabona.Hosted_Kid),
             "it trusts the hosted engine's key");
      Check (not Sawabona.Check_Quota (C, "api_call", 1)
               and then not Sawabona.Has_Feature (C, "anything"),
             "with no licence cached it grants nothing");
      Sawabona.Close (C);
   exception
      when Sawabona.Sawabona_Error =>
         Check (False, "a client for the hosted engine constructs");
   end;

   if Failures > 0 then
      Put_Line (Failures'Image & " check(s) failed");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("all checks passed");
   end if;
end Sawabona_Smoke;
