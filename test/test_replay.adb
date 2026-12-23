--  concurrent_replay, ported from sawabona-sdk-ts/test/concurrent_replay.test.ts,
--  run through the Ada SDK's own Track_Usage.
--
--  The offline usage buffer lives in the C SDK this package delegates to. The
--  scenario and its checks are the C suite's test/interleave_mock.c, so the C,
--  C++ and Ada suites run the same one: a lost replay of key A interleaved with
--  new usage under key B must keep the two keys in separate buckets and charge
--  each once.

with Ada.Text_IO;           use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings;
with Sawabona;

procedure Test_Replay is

   package CS renames Interfaces.C.Strings;

   Lost_Answer : constant int := 1;  --  SAWABONA_INTERLEAVE_LOST_ANSWER
   Refused     : constant int := 2;  --  SAWABONA_INTERLEAVE_REFUSED

   function Interleave_Start
     (Mode : int; Cache_Dir, License_Key, Product : CS.chars_ptr) return int
     with Import, Convention => C, External_Name => "sawabona_interleave_start";

   function Interleave_Finish return int
     with Import, Convention => C, External_Name => "sawabona_interleave_finish";

   Cache_Dir   : constant String := "/tmp/sawabona-ada-interleave-cache";
   License_Key : constant String := "TEST-REPLAY-LICENSE-KEY-ADA";
   Product     : constant String := "demo";

   Fails : Natural := 0;

   procedure Scenario (Mode : int; Title : String; Calls : Positive) is
      Dir_C  : CS.chars_ptr := CS.New_String (Cache_Dir);
      Key_C  : CS.chars_ptr := CS.New_String (License_Key);
      Prod_C : CS.chars_ptr := CS.New_String (Product);
      Port   : int;
   begin
      Put_Line ("  concurrent_replay - " & Title & ":");
      Flush;
      Port := Interleave_Start (Mode, Dir_C, Key_C, Prod_C);
      CS.Free (Dir_C);
      CS.Free (Key_C);
      CS.Free (Prod_C);
      if Port < 0 then
         Put_Line ("  FAIL: interleave mock did not start");
         Fails := Fails + 1;
         return;
      end if;

      declare
         Cfg : Sawabona.Config;
         C   : Sawabona.Client;
      begin
         Cfg.Server_URL := To_Unbounded_String
           ("http://127.0.0.1:" & Ada.Strings.Fixed.Trim (int'Image (Port), Ada.Strings.Left));
         Cfg.License_Key := To_Unbounded_String (License_Key);
         Cfg.Product_Slug := To_Unbounded_String (Product);
         Cfg.Cache_Dir := To_Unbounded_String (Cache_Dir);
         Cfg.Retry_Attempts := 1;
         Cfg.Timeout_Seconds := 3;
         Cfg.Allow_Unsigned_Fallback := True;
         Cfg.Allow_Insecure_Http := True;  --  a loopback test engine
         Sawabona.Create (C, Cfg);
         for I in 1 .. Calls loop
            declare
               U : constant Sawabona.Usage := Sawabona.Track_Usage (C, "live", 1);
               pragma Unreferenced (U);
            begin
               null;
            end;
         end loop;
         Sawabona.Close (C);
      exception
         when E : others =>
            Put_Line ("  FAIL: the Ada client raised " & Ada.Exceptions.Exception_Message (E));
            Fails := Fails + 1;
      end;

      Fails := Fails + Natural (Interleave_Finish);
   end Scenario;

begin
   Put_Line ("sawabona-sdk-ada offline usage replay test (concurrent_replay):");
   Scenario (Refused, "cache level: a re-buffer after take never merges into another key's bucket", 1);
   Scenario (Lost_Answer, "end to end: a lost replay interleaved with new usage charges each key once", 2);

   if Fails > 0 then
      Put_Line ("FAILED (" & Natural'Image (Fails) & " )");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("all passed");
   end if;
end Test_Replay;
