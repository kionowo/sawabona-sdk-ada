--  The offline licence token through the Ada facade.
--
--  1. The engine's Known-Answer Test, READ from
--     ../sawabona/docs/security/offline_token_kat.json (argument 1): every
--     accepted case yields its payload, every refused case raises
--     Offline_Token_Refused with its exact code. The file is loaded by
--     offline_kat_cases.c; no vector is written here, and a missing file fails
--     the run.
--  2. A malformed pinned key is a caller error (Sawabona_Error).
--  3. The README (argument 2) names every code in backticks.

with Ada.Command_Line;
with Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Interfaces;            use Interfaces;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings;  use Interfaces.C.Strings;
with System;
with Sawabona;

procedure Test_Offline_Token is

   Default_KAT : constant String := "../sawabona/docs/security/offline_token_kat.json";

   Fails : Natural := 0;

   procedure Fail (Msg : String) is
   begin
      Put_Line ("FAIL: " & Msg);
      Fails := Fails + 1;
   end Fail;

   --  ---- offline_kat_cases.c -----------------------------------------------

   function Load (Path : chars_ptr) return int
     with Import, Convention => C, External_Name => "okat_load";
   function Kid return chars_ptr
     with Import, Convention => C, External_Name => "okat_kid";
   function Pubkey return chars_ptr
     with Import, Convention => C, External_Name => "okat_pubkey";
   function N_Accepted return int
     with Import, Convention => C, External_Name => "okat_accepted";
   function N_Refused return int
     with Import, Convention => C, External_Name => "okat_refused";
   function Name (I : int) return chars_ptr
     with Import, Convention => C, External_Name => "okat_name";
   function Envelope_Ptr (I : int) return System.Address
     with Import, Convention => C, External_Name => "okat_envelope";
   function Envelope_Len (I : int) return size_t
     with Import, Convention => C, External_Name => "okat_envelope_len";
   function Product (I : int) return chars_ptr
     with Import, Convention => C, External_Name => "okat_product";
   function Now (I : int) return long_long
     with Import, Convention => C, External_Name => "okat_now";
   function Reason (I : int) return chars_ptr
     with Import, Convention => C, External_Name => "okat_reason";
   function Field (I : int; F : chars_ptr) return chars_ptr
     with Import, Convention => C, External_Name => "okat_field";
   function Time_Of (I : int; F : chars_ptr) return long_long
     with Import, Convention => C, External_Name => "okat_time";
   function Quantity (I : int) return int
     with Import, Convention => C, External_Name => "okat_quantity";
   function Max_Activations (I : int) return int
     with Import, Convention => C, External_Name => "okat_max_activations";
   function Scope_Len (I : int) return int
     with Import, Convention => C, External_Name => "okat_scope_len";
   function Scope (I, J : int) return chars_ptr
     with Import, Convention => C, External_Name => "okat_scope";
   function Meta_Len (I : int) return int
     with Import, Convention => C, External_Name => "okat_meta_len";
   function Meta_Key (I, J : int) return chars_ptr
     with Import, Convention => C, External_Name => "okat_meta_key";
   function Meta_Value (I, J : int) return chars_ptr
     with Import, Convention => C, External_Name => "okat_meta_value";

   function Envelope (I : int) return String is
      Len : constant Natural := Natural (Envelope_Len (I));
      Raw : String (1 .. Len) with Import, Address => Envelope_Ptr (I);
   begin
      return Raw;
   end Envelope;

   function Expected (I : int; F : String) return String is
      F_C : chars_ptr := New_String (F);
      V   : constant String := Value (Field (I, F_C));
   begin
      Free (F_C);
      return V;
   end Expected;

   function Expected_Time (I : int; F : String) return Long_Long_Integer is
      F_C : chars_ptr := New_String (F);
      V   : constant Long_Long_Integer := Long_Long_Integer (Time_Of (I, F_C));
   begin
      Free (F_C);
      return V;
   end Expected_Time;

   Codes : constant array (1 .. 7) of Unbounded_String :=
     (To_Unbounded_String (Sawabona.Offline_Token_Unreadable),
      To_Unbounded_String (Sawabona.Offline_Token_Unknown_Key),
      To_Unbounded_String (Sawabona.Offline_Token_Signature_Invalid),
      To_Unbounded_String (Sawabona.Offline_Token_Unsupported),
      To_Unbounded_String (Sawabona.Offline_Token_Wrong_Product),
      To_Unbounded_String (Sawabona.Offline_Token_Not_Yet_Valid),
      To_Unbounded_String (Sawabona.Offline_Token_Expired));

   procedure Compare (I : int; L : Sawabona.Offline_Licence) is
      N : constant String := Value (Name (I));
      procedure Same (F : String; Got : Unbounded_String) is
      begin
         if To_String (Got) /= Expected (I, F) then
            Fail ("KAT " & N & ": " & F & " differs");
         end if;
      end Same;
   begin
      Same ("license_id", L.License_Id);
      Same ("license_key_hash", L.License_Key_Hash);
      Same ("tenant_id", L.Tenant_Id);
      Same ("product_slug", L.Product_Slug);
      Same ("plan_slug", L.Plan_Slug);
      Same ("tier", L.Tier);
      if To_String (L.Kid) /= Value (Kid) then
         Fail ("KAT " & N & ": kid differs");
      end if;
      if L.Issued_At /= Expected_Time (I, "issued_at") then
         Fail ("KAT " & N & ": issued_at differs");
      end if;
      if L.Expires_At /= Expected_Time (I, "expires_at") then
         Fail ("KAT " & N & ": expires_at differs");
      end if;

      --  Absent scope is the whole product.
      if Scope_Len (I) < 0 then
         if L.Has_Scope then
            Fail ("KAT " & N & ": scope should be none");
         end if;
      elsif not L.Has_Scope or else Natural (L.Scope.Length) /= Natural (Scope_Len (I)) then
         Fail ("KAT " & N & ": scope differs");
      else
         for J in 0 .. Scope_Len (I) - 1 loop
            if L.Scope (Positive (J + 1)) /= Value (Scope (I, J)) then
               Fail ("KAT " & N & ": scope differs");
            end if;
         end loop;
      end if;

      --  Absent metadata is no entry.
      if Natural (L.Metadata.Length) /= Natural (Meta_Len (I)) then
         Fail ("KAT " & N & ": metadata differs");
      else
         for J in 0 .. Meta_Len (I) - 1 loop
            declare
               K : constant String := Value (Meta_Key (I, J));
            begin
               if not L.Metadata.Contains (K)
                 or else L.Metadata.Element (K) /= Value (Meta_Value (I, J))
               then
                  Fail ("KAT " & N & ": metadata differs");
               end if;
            end;
         end loop;
      end if;

      --  Absent quantity is none.
      if Quantity (I) < 0 then
         if L.Has_Quantity then
            Fail ("KAT " & N & ": quantity should be none");
         end if;
      elsif not L.Has_Quantity or else L.Quantity /= Integer_32 (Quantity (I)) then
         Fail ("KAT " & N & ": quantity differs");
      end if;

      --  Absent max_activations is none.
      if Max_Activations (I) < 0 then
         if L.Has_Max_Activations then
            Fail ("KAT " & N & ": max_activations should be none");
         end if;
      elsif not L.Has_Max_Activations
        or else L.Max_Activations /= Integer_32 (Max_Activations (I))
      then
         Fail ("KAT " & N & ": max_activations differs");
      end if;
   end Compare;

   --  A key the facade does not know is skipped whatever its type: a number,
   --  an object and an array, nested, around the keys it does know.
   procedure Run_Unknown_Keys is
      Q    : constant Character := '"';
      JSON : constant String :=
        "{" & Q & "kid" & Q & ":" & Q & "k" & Q & ","
        & Q & "future_number" & Q & ":-1.5e3,"
        & Q & "future_object" & Q & ":{" & Q & "a" & Q & ":[1,{" & Q & "b" & Q
        & ":null}]," & Q & "c" & Q & ":" & Q & "d" & Q & "},"
        & Q & "license_id" & Q & ":" & Q & "l" & Q & ","
        & Q & "future_array" & Q & ":[1," & Q & "x" & Q & ",true,false,{},[]],"
        & Q & "tenant_id" & Q & ":" & Q & "t" & Q & ","
        & Q & "tier" & Q & ":" & Q & "tier2" & Q & ","
        & Q & "expires_at" & Q & ":2,"
        & Q & "scope" & Q & ":null," & Q & "metadata" & Q & ":{},"
        & Q & "quantity" & Q & ":null," & Q & "max_activations" & Q & ":5,"
        & Q & "future_string" & Q & ":" & Q & "s" & Q & "}";
   begin
      declare
         L : constant Sawabona.Offline_Licence := Sawabona.Read_Licence_JSON (JSON);
      begin
         if To_String (L.Kid) /= "k" or else To_String (L.License_Id) /= "l"
           or else To_String (L.Tenant_Id) /= "t" or else To_String (L.Tier) /= "tier2"
           or else L.Expires_At /= 2 or else L.Has_Quantity
           or else not L.Has_Max_Activations or else L.Max_Activations /= 5
         then
            Fail ("unknown keys: the known ones were not all read");
         end if;
      end;
   exception
      when E : Sawabona.Sawabona_Error =>
         Fail ("unknown keys: refused: " & Ada.Exceptions.Exception_Message (E));
   end Run_Unknown_Keys;

   procedure Run_KAT (Path : String) is
      P_C  : chars_ptr := New_String (Path);
      Rc   : constant int := Load (P_C);
      Kids, Keys : Sawabona.String_Vector;
   begin
      Free (P_C);
      if Rc /= 0 then
         Fail ("the offline-token KAT " & Path & " is missing. Check out kionowo/sawabona "
               & "beside this repository (or set SAWABONA_FFI_DIR); this test never skips.");
         return;
      end if;
      if N_Accepted = 0 or else N_Refused = 0 then
         Fail ("the KAT " & Path & " has no accepted or no refused case");
         return;
      end if;
      Kids.Append (Value (Kid));
      Keys.Append (Value (Pubkey));

      for I in 0 .. N_Accepted + N_Refused - 1 loop
         declare
            N    : constant String := Value (Name (I));
            Want : constant String := Value (Reason (I));
         begin
            if I >= N_Accepted then
               declare
                  Known : Boolean := False;
               begin
                  for C of Codes loop
                     Known := Known or else To_String (C) = Want;
                  end loop;
                  if not Known then
                     Fail ("KAT " & N & ": reason " & Want & " is not one of the seven codes");
                  end if;
               end;
            end if;
            declare
               L : constant Sawabona.Offline_Licence :=
                 Sawabona.Verify_Offline_Token
                   (Envelope (I), Kids, Keys, Value (Product (I)),
                    Long_Long_Integer (Now (I)));
            begin
               if I >= N_Accepted then
                  Fail ("KAT " & N & ": want " & Want & ", got accepted");
               else
                  Compare (I, L);
               end if;
            end;
         exception
            when E : Sawabona.Offline_Token_Refused =>
               declare
                  Got : constant String :=
                    Sawabona.Refusal_Code (Ada.Exceptions.Exception_Message (E));
               begin
                  if I < N_Accepted then
                     Fail ("KAT " & N & ": want accepted, got "
                           & Ada.Exceptions.Exception_Message (E));
                  elsif Got /= Want then
                     Fail ("KAT " & N & ": want " & Want & ", got " & Got);
                  end if;
               end;
            when E : others =>
               Fail ("KAT " & N & ": " & Ada.Exceptions.Exception_Information (E));
         end;
      end loop;
      Put_Line ("offline-token KAT:" & int'Image (N_Accepted) & " accepted +"
                & int'Image (N_Refused) & " refused cases from " & Path);
   end Run_KAT;

   procedure Run_Caller_Error is
      Kids, Keys : Sawabona.String_Vector;
   begin
      Kids.Append ("k");
      Keys.Append ("AAAA");
      declare
         L : constant Sawabona.Offline_Licence :=
           Sawabona.Verify_Offline_Token ("{}", Kids, Keys, "p", 0);
         pragma Unreferenced (L);
      begin
         Fail ("malformed_pin: want Sawabona_Error, got accepted");
      end;
   exception
      when Sawabona.Sawabona_Error => null;
      when E : others =>
         Fail ("malformed_pin: want Sawabona_Error, got "
               & Ada.Exceptions.Exception_Name (E));
   end Run_Caller_Error;

   procedure Run_README (Path : String) is
      F    : File_Type;
      Text : Unbounded_String;
   begin
      Open (F, In_File, Path);
      while not End_Of_File (F) loop
         Append (Text, Get_Line (F) & ASCII.LF);
      end loop;
      Close (F);
      for C of Codes loop
         if Ada.Strings.Fixed.Index (To_String (Text), "`" & To_String (C) & "`") = 0 then
            Fail ("README.md does not list `" & To_String (C) & "`");
         end if;
      end loop;
   exception
      when Name_Error => Fail ("cannot read " & Path);
   end Run_README;

   KAT_Path : constant String :=
     (if Ada.Command_Line.Argument_Count >= 1 then Ada.Command_Line.Argument (1)
      else Default_KAT);
   README_Path : constant String :=
     (if Ada.Command_Line.Argument_Count >= 2 then Ada.Command_Line.Argument (2)
      else "README.md");
begin
   Run_KAT (KAT_Path);
   Run_Unknown_Keys;
   Run_Caller_Error;
   Run_README (README_Path);
   if Fails > 0 then
      Put_Line ("test_offline_token:" & Natural'Image (Fails) & " failure(s)");
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   else
      Put_Line ("test_offline_token: OK");
   end if;
end Test_Offline_Token;
