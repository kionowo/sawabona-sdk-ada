--  The server URL must protect the licence key — through the Ada facade.
--
--  This SDK wraps the C client, so what decides where the key may go is that
--  implementation and libcurl's URL parser inside it. The table is the C suite's
--  test/server_url_cases.c, so the C, C++ and Ada suites run exactly the same
--  cases: one added there is added here.

with Ada.Text_IO;           use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings;  use type Interfaces.C.Strings.chars_ptr;
with Interfaces.C.Pointers;
with Sawabona;

procedure Test_Server_URL is

   package CS renames Interfaces.C.Strings;

   --  Mirrors `sawabona_url_case` in server_url_cases.h, field for field.
   type URL_Case is record
      URL                 : CS.chars_ptr;
      Allow_Insecure_Http : int;
      Must_Be_Refused     : int;
      Why                 : CS.chars_ptr;   --  Null_Ptr when the case must build
      What                : CS.chars_ptr;
   end record with Convention => C;

   Empty_Case : constant URL_Case :=
     (CS.Null_Ptr, 0, 0, CS.Null_Ptr, CS.Null_Ptr);

   type Case_Array is array (size_t range <>) of aliased URL_Case;

   package CP is new Interfaces.C.Pointers (size_t, URL_Case, Case_Array, Empty_Case);

   function Cases (Count : access size_t) return CP.Pointer
     with Import, Convention => C, External_Name => "sawabona_url_cases";

   Cache_Dir : constant String := "/tmp/sawabona-ada-server-url-cache";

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

   --  The refusal, or "" when the client was built.
   function Refusal_For (URL : String; Allow_Insecure_Http : Boolean) return String is
      C   : Sawabona.Client;
      Cfg : Sawabona.Config;
   begin
      Cfg.Server_URL := To_Unbounded_String (URL);
      Cfg.License_Key := To_Unbounded_String ("SERVER-URL-TEST-KEY");
      Cfg.Product_Slug := To_Unbounded_String ("demo");
      Cfg.Cache_Dir := To_Unbounded_String (Cache_Dir);
      Cfg.Allow_Unsigned_Fallback := True;  --  not what is under test here
      Cfg.Allow_Insecure_Http := Allow_Insecure_Http;
      Sawabona.Create (C, Cfg);
      Sawabona.Close (C);
      return "";
   exception
      when E : Sawabona.Sawabona_Error =>
         declare
            Message : constant String := Ada.Exceptions.Exception_Message (E);
         begin
            if Message = "" then
               return "(refused with no message)";
            end if;
            return Message;
         end;
   end Refusal_For;

   Count  : aliased size_t := 0;
   Cursor : CP.Pointer;

begin
   Put_Line ("sawabona-sdk-ada: the server URL must protect the licence key:");

   --  Walked with pointer arithmetic: the array comes from C and its length
   --  lives only in Count.
   Cursor := Cases (Count'Access);
   for I in 1 .. Count loop
      declare
         Item    : constant URL_Case := Cursor.all;
         URL     : constant String := CS.Value (Item.URL);
         What    : constant String := CS.Value (Item.What);
         Message : constant String := Refusal_For (URL, Item.Allow_Insecure_Http /= 0);
         Label   : constant String := What & " (" & URL & ")";
      begin
         if Item.Must_Be_Refused /= 0 then
            Check (Ada.Strings.Fixed.Index (Message, CS.Value (Item.Why)) > 0, Label);
         else
            Check (Message = "", Label);
         end if;
      end;
      CP.Increment (Cursor);
   end loop;

   if Fails > 0 then
      Put_Line ("FAILED (" & Natural'Image (Fails) & ")");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("all passed");
   end if;
end Test_Server_URL;
