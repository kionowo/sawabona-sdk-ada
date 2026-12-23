--  The entitlement names the licence KEY it was issued for — through the Ada
--  facade.
--
--  An envelope taken from another customer's cache and dropped in here carries a
--  real signature, this product, this machine, and a licence id copied out of
--  the same file. The one thing it cannot carry is a digest of the key THIS
--  client is configured with, which is what refuses it.
--
--  The seeding is the C suite's test/transplant_mock.c, so the C, C++ and Ada
--  suites run the same scenario — the same arrangement test_replay already uses
--  for the interleaved-replay one.

with Ada.Text_IO;           use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings; use type Interfaces.C.Strings.chars_ptr;
with Sawabona;

procedure Test_Transplant is

   package CS renames Interfaces.C.Strings;

   Pubkey_Cap : constant := 128;

   function Seed_Transplant
     (Cache_Dir, License_Key, Product_Slug, Envelope_License_Key : CS.chars_ptr;
      Pubkey_B64 : CS.chars_ptr; Pubkey_Cap : size_t) return int
     with Import, Convention => C,
          External_Name => "sawabona_test_seed_transplant";

   Kid         : constant String := "ed25519-transplant-test";
   Cache_Dir   : constant String := "/tmp/sawabona-ada-transplant-cache";
   License_Key : constant String := "ADA-TRANSPLANT-LICENSE-KEY";
   Other_Key   : constant String := "SOMEBODY-ELSES-LICENSE-KEY";
   Product     : constant String := "demo";

   Fails : Natural := 0;

   procedure Check (Cond : Boolean; Msg : String) is
   begin
      if Cond then
         Put_Line ("  ok: " & Msg);
      else
         Put_Line ("  FAIL: " & Msg);
         Fails := Fails + 1;
      end if;
      Flush;
   end Check;

   --  Seed the cache with an envelope issued for Envelope_Key (empty = an
   --  engine that does not sign the binding yet) and return the pinned public
   --  key the seeded envelope was signed with.
   function Seed (Envelope_Key : String) return String is
      Dir_C   : CS.chars_ptr := CS.New_String (Cache_Dir);
      Key_C   : CS.chars_ptr := CS.New_String (License_Key);
      Prod_C  : CS.chars_ptr := CS.New_String (Product);
      Env_C   : CS.chars_ptr :=
        (if Envelope_Key = "" then CS.Null_Ptr else CS.New_String (Envelope_Key));
      Pub_C   : CS.chars_ptr := CS.New_String (String'(1 .. Pubkey_Cap => ' '));
      Rc      : int;
   begin
      Rc := Seed_Transplant (Dir_C, Key_C, Prod_C, Env_C, Pub_C, size_t (Pubkey_Cap));
      CS.Free (Dir_C);
      CS.Free (Key_C);
      CS.Free (Prod_C);
      if Env_C /= CS.Null_Ptr then
         CS.Free (Env_C);
      end if;
      if Rc /= 0 then
         CS.Free (Pub_C);
         Put_Line ("  FAIL: could not seed the cache");
         Fails := Fails + 1;
         return "";
      end if;
      declare
         Pub : constant String := CS.Value (Pub_C);
      begin
         CS.Free (Pub_C);
         return Pub;
      end;
   end Seed;

   --  Build a client pinned to Pub, reading the seeded cache. Nothing answers
   --  on the server URL, so the cache is what decides.
   procedure Open (C : in out Sawabona.Client; Pub : String) is
      Cfg : Sawabona.Config;
   begin
      Cfg.Server_URL := To_Unbounded_String ("http://127.0.0.1:9");
      Cfg.Allow_Insecure_Http := True;
      Cfg.License_Key := To_Unbounded_String (License_Key);
      Cfg.Product_Slug := To_Unbounded_String (Product);
      Cfg.Cache_Dir := To_Unbounded_String (Cache_Dir);
      Cfg.Retry_Attempts := 1;
      Cfg.Timeout_Seconds := 2;
      Cfg.Trusted_Kids.Append (Kid);
      Cfg.Trusted_Pubkeys.Append (Pub);
      Sawabona.Create (C, Cfg);
   end Open;

   --  Does the offline fallback serve this entry at all?
   function Serves (C : Sawabona.Client) return Boolean is
      V : Sawabona.Validation;
   begin
      V := Sawabona.Validate (C);
      return V.Valid;
   exception
      when others =>
         return False;
   end Serves;

   procedure Scenario (Envelope_Key : String; Expect_Served : Boolean; What : String) is
      C   : Sawabona.Client;
      Pub : constant String := Seed (Envelope_Key);
   begin
      if Pub = "" then
         return;
      end if;
      Open (C, Pub);
      Check (Sawabona.Check_Quota (C, "api_call", 1) = Expect_Served,
             What & ": the quota answer");
      Check (Serves (C) = Expect_Served, What & ": the offline fallback");
      Sawabona.Close (C);
   end Scenario;

begin
   Put_Line ("sawabona-sdk-ada cross-licence transplant:");
   Scenario (Other_Key, False, "an envelope issued for another licence key");
   Scenario ("", False, "an offline envelope with no licence-key binding");
   Scenario (License_Key, True, "control: our own entitlement");

   if Fails > 0 then
      Put_Line ("FAILED (" & Natural'Image (Fails) & ")");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("all passed");
   end if;
end Test_Transplant;
