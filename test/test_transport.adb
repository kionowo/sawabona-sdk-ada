--  The development loopback mode ignores a system proxy — through the Ada facade.
--
--  This SDK wraps the C client, so the proxy decision is made there. The socket
--  plumbing is the C suite's test/transport_probe.c, so the C, C++ and Ada
--  suites watch the same thing; what differs is only which client drives it.

with Ada.Text_IO;           use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings;
with Sawabona;

procedure Test_Transport is

   package CS renames Interfaces.C.Strings;

   function Start_Proxy return int
     with Import, Convention => C, External_Name => "sawabona_probe_start_proxy";

   function Proxy_Was_Reached
     (Fd : int; Line : CS.chars_ptr; Cap : unsigned_long) return int
     with Import, Convention => C, External_Name => "sawabona_probe_proxy_was_reached";

   procedure Clear_Proxy_Env
     with Import, Convention => C, External_Name => "sawabona_probe_clear_proxy_env";

   Cap       : constant := 512;
   Cache_Dir : constant String := "/tmp/sawabona-ada-transport-cache";

   Listener : int;
   Line     : CS.chars_ptr := CS.New_String (String'(1 .. Cap => ' '));
   Reached  : int;

begin
   Put_Line ("sawabona-sdk-ada: the loopback mode ignores a system proxy:");

   Listener := Start_Proxy;
   if Listener < 0 then
      Put_Line ("  FAIL: could not open the watched socket");
      Ada.Command_Line.Set_Exit_Status (1);
      return;
   end if;

   declare
      C   : Sawabona.Client;
      Cfg : Sawabona.Config;
   begin
      Cfg.Server_URL := To_Unbounded_String ("http://127.0.0.1:9");  --  nothing answers
      Cfg.Allow_Insecure_Http := True;
      Cfg.License_Key := To_Unbounded_String ("TRANSPORT-GUARD-KEY");
      Cfg.Product_Slug := To_Unbounded_String ("demo");
      Cfg.Cache_Dir := To_Unbounded_String (Cache_Dir);
      Cfg.Retry_Attempts := 1;
      Cfg.Timeout_Seconds := 2;
      Cfg.Allow_Unsigned_Fallback := True;
      Sawabona.Create (C, Cfg);

      --  Every outcome is fine; what is under test is where the bytes went.
      declare
         V : Sawabona.Validation;
         pragma Unreferenced (V);
      begin
         V := Sawabona.Validate (C);
      exception
         when others => null;
      end;
      declare
         U : Sawabona.Usage;
         pragma Unreferenced (U);
      begin
         U := Sawabona.Track_Usage (C, "api_call", 1);
      exception
         when others => null;
      end;
      Sawabona.Close (C);
   exception
      when others =>
         Put_Line ("  FAIL: the client would not build");
         Ada.Command_Line.Set_Exit_Status (1);
   end;

   Reached := Proxy_Was_Reached (Listener, Line, unsigned_long (Cap));
   Clear_Proxy_Env;

   if Reached /= 0 then
      Put_Line ("  FAIL: the licence key was sent to the proxy");
      Put_Line ("        it saw: " & CS.Value (Line));
      Put_Line ("FAILED ( 1)");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("  ok: the proxy received nothing");
      Put_Line ("all passed");
   end if;
   CS.Free (Line);
end Test_Transport;
