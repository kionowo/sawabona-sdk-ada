--  Every failing validation, through the Ada facade, must release what it took.
--
--  The allocation at issue lives in the C SDK this package delegates to:
--  validate_online keeps the challenge id alive past its request, and seven of
--  the nine ways out of that function used to walk past it. This package is a
--  thin Interfaces.C facade over that client, so it inherits the fix — and this
--  test is what proves the facade reaches it and adds nothing of its own.
--
--  The scenarios and the mock engine are the C suite's (validate_leak_mock.c),
--  so the C, C++ and Ada suites run the same ones. LeakSanitizer is the
--  verdict: it names the function that lost an allocation, and this program
--  exits non-zero when it does.

with Ada.Text_IO;           use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings;
with Sawabona;

procedure Test_Validate_Leak is

   package CS renames Interfaces.C.Strings;

   Scenario_Count : constant int := 11;  --  SAWABONA_LEAK_SCENARIO_COUNT
   Bad_Signature  : constant int := 9;   --  SAWABONA_LEAK_BAD_SIGNATURE
   No_Entitlement : constant int := 10;  --  SAWABONA_LEAK_NO_ENTITLEMENT

   function Leak_Start
     (Scenario : int; Cache_Dir, License_Key, Product : CS.chars_ptr) return int
     with Import, Convention => C, External_Name => "sawabona_leakmock_start";

   procedure Leak_Mark
     with Import, Convention => C, External_Name => "sawabona_leakmock_mark";

   procedure Leak_Split
     with Import, Convention => C, External_Name => "sawabona_leakmock_split";

   function Leak_Finish (Iterations : int) return int
     with Import, Convention => C, External_Name => "sawabona_leakmock_finish";

   Cache_Dir   : constant String := "/tmp/sawabona-ada-leak-cache";
   License_Key : constant String := "TEST-LEAK-LICENSE-KEY-ADA";
   Product     : constant String := "demo";
   Kid         : constant String := "ed25519-leak-test";
   Pubkey      : constant String := "UlmFeg3G/WkRNYbN+1AuEgBda/wzJ021ciusAjNYkKE=";

   Warmup     : constant := 2;
   Iterations : constant := 6;

   Fails : Natural := 0;

   procedure One_Validation (URL : String; Pin_Key : Boolean) is
      Cfg : Sawabona.Config;
      C   : Sawabona.Client;
   begin
      Cfg.Server_URL      := To_Unbounded_String (URL);
      Cfg.License_Key     := To_Unbounded_String (License_Key);
      Cfg.Allow_Insecure_Http := True;  --  a loopback test engine
      Cfg.Product_Slug    := To_Unbounded_String (Product);
      Cfg.Cache_Dir       := To_Unbounded_String (Cache_Dir);
      Cfg.Timeout_Seconds := 2;
      Cfg.Retry_Attempts  := 1;
      if Pin_Key then
         Cfg.Trusted_Kids.Append (Kid);
         Cfg.Trusted_Pubkeys.Append (Pubkey);
      else
         Cfg.Allow_Unsigned_Fallback := True;
      end if;

      Sawabona.Create (C, Cfg);
      declare
         V : constant Sawabona.Validation := Sawabona.Validate (C);
         pragma Unreferenced (V);
      begin
         null;  --  Every scenario here fails; what matters is what is left.
      end;
      Sawabona.Close (C);
   exception
      when others =>
         --  A refusal, an exhausted retry, or a posture the scenario asked for.
         begin
            Sawabona.Close (C);
         exception
            when others => null;
         end;
   end One_Validation;

begin
   Put_Line ("sawabona-sdk-ada validation leak test, under LeakSanitizer:");
   Flush;

   for Scenario in 0 .. Scenario_Count - 1 loop
      declare
         Pin_Key : constant Boolean :=
           (Scenario = Bad_Signature or else Scenario = No_Entitlement);
         Dir_C   : CS.chars_ptr := CS.New_String (Cache_Dir);
         Key_C   : CS.chars_ptr := CS.New_String (License_Key);
         Prod_C  : CS.chars_ptr := CS.New_String (Product);
         Port    : int;
      begin
         Port := Leak_Start (Scenario, Dir_C, Key_C, Prod_C);
         CS.Free (Dir_C);
         CS.Free (Key_C);
         CS.Free (Prod_C);

         if Port < 0 then
            Put_Line ("  FAIL: the mock engine did not start");
            Fails := Fails + 1;
         else
            declare
               Port_Image : constant String :=
                 Ada.Strings.Fixed.Trim (int'Image (Port), Ada.Strings.Both);
               URL : constant String := "http://127.0.0.1:" & Port_Image;
            begin
               for I in 1 .. Warmup loop
                  One_Validation (URL, Pin_Key);
               end loop;
               Leak_Mark;
               for I in 1 .. Iterations loop
                  One_Validation (URL, Pin_Key);
               end loop;
               Leak_Split;
               for I in 1 .. Iterations loop
                  One_Validation (URL, Pin_Key);
               end loop;
               Fails := Fails + Natural (Leak_Finish (int (Iterations)));
            end;
         end if;
      end;
   end loop;

   if Fails > 0 then
      Put_Line ("FAILED (" & Natural'Image (Fails) & " )");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("all passed");
   end if;
end Test_Validate_Leak;
