--  A refusal drops the licence, and its cleanup failure is reported beside it
--  — through the Ada facade.
--
--  The behaviour lives in the C client; this checks the facade carries it:
--  Invalidate_Cache raises when files stay on disk (after the licence is
--  gone), Cache_Cleanup_Error names the file after a refusal raised by
--  Validate, and a client that refused its cache does not serve it again
--  offline.
--
--  The seeding is the C suite's test/transplant_mock.c, as in test_transplant.

with Ada.Text_IO;           use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Directories;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings; use type Interfaces.C.Strings.chars_ptr;
with Sawabona;

procedure Test_Revocation is

   package CS renames Interfaces.C.Strings;
   package AD renames Ada.Directories;

   Pubkey_Cap : constant := 128;

   function Seed_Transplant
     (Cache_Dir, License_Key, Product_Slug, Envelope_License_Key : CS.chars_ptr;
      Pubkey_B64 : CS.chars_ptr; Pubkey_Cap : size_t) return int
     with Import, Convention => C,
          External_Name => "sawabona_test_seed_transplant";

   Kid         : constant String := "ed25519-transplant-test";
   Cache_Dir   : constant String := "/tmp/sawabona-ada-revocation-cache";
   License_Key : constant String := "ADA-REVOCATION-LICENSE-KEY";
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

   --  Seed an envelope issued for Envelope_Key; returns the key to pin.
   function Seed (Envelope_Key : String) return String is
      Dir_C  : CS.chars_ptr := CS.New_String (Cache_Dir);
      Key_C  : CS.chars_ptr := CS.New_String (License_Key);
      Prod_C : CS.chars_ptr := CS.New_String (Product);
      Env_C  : CS.chars_ptr := CS.New_String (Envelope_Key);
      Pub_C  : CS.chars_ptr := CS.New_String (String'(1 .. Pubkey_Cap => ' '));
      Rc     : int;
   begin
      Rc := Seed_Transplant (Dir_C, Key_C, Prod_C, Env_C, Pub_C, size_t (Pubkey_Cap));
      CS.Free (Dir_C);
      CS.Free (Key_C);
      CS.Free (Prod_C);
      CS.Free (Env_C);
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

   function Serves (C : Sawabona.Client) return Boolean is
      V : Sawabona.Validation;
   begin
      V := Sawabona.Validate (C);
      return V.Valid;
   exception
      when others =>
         return False;
   end Serves;

   --  A non-empty directory where the usage spool belongs, named after the
   --  seeded entry (license_<hash>.json -> license_<hash>.usage.json):
   --  remove(3) refuses it, which is a real removal failure.
   procedure Block_Spool is
      S     : AD.Search_Type;
      E     : AD.Directory_Entry_Type;
      Entry_Name : Unbounded_String;
   begin
      AD.Start_Search (S, Cache_Dir, "license_*.json");
      AD.Get_Next_Entry (S, E);
      Entry_Name := To_Unbounded_String (AD.Simple_Name (E));
      AD.End_Search (S);
      declare
         N     : constant String := To_String (Entry_Name);
         Spool : constant String :=
           Cache_Dir & "/" & N (N'First .. N'Last - 5) & ".usage.json";
         F     : File_Type;
      begin
         AD.Create_Path (Spool);
         Create (F, Out_File, Spool & "/keep");
         Close (F);
      end;
   end Block_Spool;

   C, Fresh : Sawabona.Client;
   Raised   : Boolean := False;

begin
   Put_Line ("sawabona-sdk-ada revocation through the facade:");
   if AD.Exists (Cache_Dir) then
      AD.Delete_Tree (Cache_Dir);
   end if;
   AD.Create_Path (Cache_Dir);

   --  1) Invalidate_Cache that cannot remove the files: raises, licence gone.
   Open (C, Seed (License_Key));
   Check (Serves (C), "the cached entitlement is served offline");
   Block_Spool;
   begin
      Sawabona.Invalidate_Cache (C);
   exception
      when Sawabona.Sawabona_Error =>
         Raised := True;
   end;
   Check (Raised, "Invalidate_Cache reports the file it could not remove");
   Check (Sawabona.Cache_Cleanup_Error (C) /= "",
          "and says which: " & Sawabona.Cache_Cleanup_Error (C));
   Check (not Sawabona.Check_Quota (C, "api_call", 1),
          "Check_Quota reads nothing after the refusal");

   --  2) The same client does not serve a cache it refused, even a good one.
   declare
      Pub : constant String := Seed (License_Key);
      pragma Unreferenced (Pub);
   begin
      Check (not Serves (C), "a refused cache is not served again offline");
   end;
   Sawabona.Close (C);

   --  3) A refusal raised by Validate leaves its cleanup failure readable.
   Open (Fresh, Seed (Other_Key));  --  an envelope for another licence
   Check (not Serves (Fresh), "an entitlement for another licence is refused");
   Check (Sawabona.Cache_Cleanup_Error (Fresh) /= "",
          "the cleanup failure is reported beside the refusal: "
          & Sawabona.Cache_Cleanup_Error (Fresh));
   Sawabona.Close (Fresh);

   AD.Delete_Tree (Cache_Dir);
   if Fails > 0 then
      Put_Line ("FAILED (" & Natural'Image (Fails) & ")");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("all passed");
   end if;
end Test_Revocation;
