with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings;  use Interfaces.C.Strings;
with Interfaces.C.Pointers;
with System;

package body Sawabona is

   --  Result codes from the C SDK (sawabona.h).
   SDK_OK          : constant := 0;
   SDK_ERR         : constant := 1;
   SDK_ERR_INVALID : constant := 2;
   SDK_ERR_USAGE   : constant := 3;
   pragma Unreferenced (SDK_ERR);

   --  ---- C struct mirrors (Convention => C) -------------------------------
   --  C_Config and C_Validation live in the private part of the spec (so the
   --  test-only child Sawabona.Abi_Assertions can assert their layouts); the
   --  rest stay here.

   use type System.Address;
   use type CP.Pointer;

   type C_Usage is record
      Status        : chars_ptr;
      Message       : chars_ptr;
      Current_Usage : Interfaces.C.long;
      Usage_Limit   : Interfaces.C.long;
   end record with Convention => C;

   --  ---- C SDK imports ----------------------------------------------------

   function C_Client_New (Cfg : access C_Config; Err : access chars_ptr)
                          return System.Address
     with Import => True, Convention => C, External_Name => "sawabona_client_new";

   procedure C_Client_Free (C : System.Address)
     with Import => True, Convention => C, External_Name => "sawabona_client_free";

   function C_Validate (C : System.Address; Out_V : access C_Validation;
                        Err : access chars_ptr) return Interfaces.C.int
     with Import => True, Convention => C, External_Name => "sawabona_validate";

   procedure C_Validation_Free (V : access C_Validation)
     with Import => True, Convention => C, External_Name => "sawabona_validation_free";

   function C_Track_Usage
     (C : System.Address; Event_Type : chars_ptr; Quantity : Interfaces.C.long;
      Metadata_JSON : chars_ptr; Out_U : access C_Usage; Err : access chars_ptr)
      return Interfaces.C.int
     with Import => True, Convention => C, External_Name => "sawabona_track_usage";

   procedure C_Usage_Free (U : access C_Usage)
     with Import => True, Convention => C, External_Name => "sawabona_usage_free";

   function C_Check_Quota (C : System.Address; Event_Type : chars_ptr;
                           Quantity : Interfaces.C.long) return Interfaces.C.int
     with Import => True, Convention => C, External_Name => "sawabona_check_quota";

   function C_Has_Feature (C : System.Address; Feature : chars_ptr)
                          return Interfaces.C.int
     with Import => True, Convention => C, External_Name => "sawabona_has_feature";

   function C_Invalidate_Cache (C : System.Address) return Interfaces.C.int
     with Import => True, Convention => C, External_Name => "sawabona_invalidate_cache";

   function C_Client_Trusts_Kid (C : System.Address; Kid : chars_ptr)
                                return Interfaces.C.int
     with Import => True, Convention => C,
          External_Name => "sawabona_client_trusts_kid";

   --  Owned by the C client; copied out at once, never freed here.
   function C_Cache_Cleanup_Error (C : System.Address) return chars_ptr
     with Import => True, Convention => C, External_Name => "sawabona_cache_cleanup_error";

   --  Error strings returned via the C SDK's `char **err` out-params are
   --  allocated by the C SDK (xstrdup/malloc) and MUST be released with the C
   --  SDK's own free (libc free), not the kernel's sawabona_string_free —
   --  mixing the two is cross-allocator UB.
   procedure C_String_Free (S : chars_ptr)
     with Import => True, Convention => C, External_Name => "sawabona_free_string";

   function C_Verify_Entitlement
     (Envelope_JSON : chars_ptr;
      Kids          : System.Address;
      Pubkeys_B64   : System.Address;
      N_Keys        : size_t;
      Now_Unix      : Interfaces.C.long_long;
      Out_Claims    : access chars_ptr;
      Err           : access chars_ptr) return Interfaces.C.int
     with Import => True, Convention => C,
          External_Name => "sawabona_verify_entitlement";

   function C_Verify_Offline_Token
     (Envelope     : System.Address;
      Envelope_Len : size_t;
      Kids         : System.Address;
      Pubkeys_B64  : System.Address;
      N_Keys       : size_t;
      Product_Slug : chars_ptr;
      Now_Unix     : Interfaces.C.long_long;
      Out_Licence  : access chars_ptr;
      Out_Reason   : access chars_ptr;
      Err          : access chars_ptr) return Interfaces.C.int
     with Import => True, Convention => C,
          External_Name => "sawabona_verify_offline_token";

   --  ---- helpers ----------------------------------------------------------

   function To_Str (P : chars_ptr) return Unbounded_String is
     (if P = Null_Ptr then Null_Unbounded_String
      else To_Unbounded_String (Value (P)));

   --  ---- public API -------------------------------------------------------

   function Has_Feature (V : Validation; Feature : String) return Boolean is
   begin
      for F of V.Features loop
         if F = Feature then
            return True;
         end if;
      end loop;
      return False;
   end Has_Feature;

   function Is_Offline (U : Usage) return Boolean is
     (To_String (U.Status) = "offline");

   function Verify_Entitlement
     (Envelope_JSON : String;
      Kids          : String_Vector;
      Pubkeys_B64   : String_Vector;
      Now_Unix      : Long_Integer) return String
   is
      N         : constant Natural := Natural (Kids.Length);
      Kids_Arr  : chars_ptr_array (1 .. size_t (N));
      Keys_Arr  : chars_ptr_array (1 .. size_t (N));
      Env_C     : chars_ptr := New_String (Envelope_JSON);
      Claims    : aliased chars_ptr := Null_Ptr;
      Err       : aliased chars_ptr := Null_Ptr;
      Kids_Addr : System.Address := System.Null_Address;
      Keys_Addr : System.Address := System.Null_Address;
      RC        : Interfaces.C.int;
   begin
      for I in 1 .. N loop
         Kids_Arr (size_t (I)) := New_String (Kids (I));
         Keys_Arr (size_t (I)) := New_String (Pubkeys_B64 (I));
      end loop;
      if N > 0 then
         Kids_Addr := Kids_Arr (1)'Address;
         Keys_Addr := Keys_Arr (1)'Address;
      end if;

      RC := C_Verify_Entitlement
        (Env_C, Kids_Addr, Keys_Addr, size_t (N),
         Interfaces.C.long_long (Now_Unix), Claims'Access, Err'Access);

      Free (Env_C);
      for I in 1 .. N loop
         Free (Kids_Arr (size_t (I)));
         Free (Keys_Arr (size_t (I)));
      end loop;

      if RC /= SDK_OK then
         declare
            Msg : constant Unbounded_String := To_Str (Err);
         begin
            if Err /= Null_Ptr then C_String_Free (Err); end if;
            if Claims /= Null_Ptr then C_String_Free (Claims); end if;
            raise License_Invalid
              with (if Msg = Null_Unbounded_String then "entitlement verification failed"
                    else To_String (Msg));
         end;
      end if;

      declare
         Result : constant Unbounded_String := To_Str (Claims);
      begin
         if Claims /= Null_Ptr then C_String_Free (Claims); end if;
         if Err /= Null_Ptr then C_String_Free (Err); end if;
         return To_String (Result);
      end;
   end Verify_Entitlement;

   --  Reads the licence JSON sawabona_verify_offline_token writes: one object
   --  of strings, integers, null, an array of strings and an object of
   --  strings. Escapes are decoded here, so a string holding an escaped NUL
   --  comes back whole.
   package Licence_Reader is
      type Reader (Length : Natural) is record
         T : String (1 .. Length);
         I : Positive := 1;
      end record;
      procedure Expect (R : in out Reader; C : Character);
      function Peek (R : in out Reader; C : Character) return Boolean;
      function Literal (R : in out Reader; W : String) return Boolean;
      function Read_String (R : in out Reader) return String;
      function Read_Integer (R : in out Reader) return Long_Long_Integer;
      --  Any one value, whatever its type. Reading an unknown key as a string
      --  made a C library that added a number-valued key unreadable here.
      procedure Skip (R : in out Reader);
   end Licence_Reader;

   package body Licence_Reader is
      procedure Bad is
      begin
         raise Sawabona_Error with "the C SDK returned a licence this facade cannot read";
      end Bad;

      procedure WS (R : in out Reader) is
      begin
         while R.I <= R.Length and then R.T (R.I) in ' ' | ASCII.HT | ASCII.LF | ASCII.CR loop
            R.I := R.I + 1;
         end loop;
      end WS;

      procedure Expect (R : in out Reader; C : Character) is
      begin
         WS (R);
         if R.I > R.Length or else R.T (R.I) /= C then
            Bad;
         end if;
         R.I := R.I + 1;
      end Expect;

      function Peek (R : in out Reader; C : Character) return Boolean is
      begin
         WS (R);
         return R.I <= R.Length and then R.T (R.I) = C;
      end Peek;

      function Literal (R : in out Reader; W : String) return Boolean is
      begin
         WS (R);
         if R.I + W'Length - 1 <= R.Length
           and then R.T (R.I .. R.I + W'Length - 1) = W
         then
            R.I := R.I + W'Length;
            return True;
         end if;
         return False;
      end Literal;

      function Hex4 (R : in out Reader) return Natural is
         V : Natural := 0;
      begin
         if R.I + 3 > R.Length then
            Bad;
         end if;
         for K in 0 .. 3 loop
            declare
               C : constant Character := R.T (R.I + K);
            begin
               V := V * 16 + (case C is
                  when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
                  when 'a' .. 'f' => Character'Pos (C) - Character'Pos ('a') + 10,
                  when 'A' .. 'F' => Character'Pos (C) - Character'Pos ('A') + 10,
                  when others => 16#10000#);
               if V >= 16#10000# then
                  Bad;
               end if;
            end;
         end loop;
         R.I := R.I + 4;
         return V;
      end Hex4;

      procedure Put_UTF8 (O : in out Unbounded_String; CP : Natural) is
         function B (V : Natural) return Character is (Character'Val (V));
      begin
         if CP < 16#80# then
            Append (O, B (CP));
         elsif CP < 16#800# then
            Append (O, B (16#C0# + CP / 64));
            Append (O, B (16#80# + CP mod 64));
         elsif CP < 16#10000# then
            Append (O, B (16#E0# + CP / 4096));
            Append (O, B (16#80# + (CP / 64) mod 64));
            Append (O, B (16#80# + CP mod 64));
         else
            Append (O, B (16#F0# + CP / 262144));
            Append (O, B (16#80# + (CP / 4096) mod 64));
            Append (O, B (16#80# + (CP / 64) mod 64));
            Append (O, B (16#80# + CP mod 64));
         end if;
      end Put_UTF8;

      function Read_String (R : in out Reader) return String is
         O : Unbounded_String;
      begin
         Expect (R, '"');
         while R.I <= R.Length and then R.T (R.I) /= '"' loop
            if R.T (R.I) /= '\' then
               Append (O, R.T (R.I));
               R.I := R.I + 1;
            else
               if R.I + 1 > R.Length then
                  Bad;
               end if;
               declare
                  E : constant Character := R.T (R.I + 1);
               begin
                  R.I := R.I + 2;
                  case E is
                     when '"' | '\' | '/' => Append (O, E);
                     when 'b' => Append (O, ASCII.BS);
                     when 'f' => Append (O, ASCII.FF);
                     when 'n' => Append (O, ASCII.LF);
                     when 'r' => Append (O, ASCII.CR);
                     when 't' => Append (O, ASCII.HT);
                     when 'u' =>
                        declare
                           CP : Natural := Hex4 (R);
                        begin
                           if CP in 16#D800# .. 16#DBFF#
                             and then R.I + 1 <= R.Length
                             and then R.T (R.I .. R.I + 1) = "\u"
                           then
                              R.I := R.I + 2;
                              CP := 16#10000# + (CP - 16#D800#) * 1024
                                + (Hex4 (R) - 16#DC00#);
                           end if;
                           Put_UTF8 (O, CP);
                        end;
                     when others => Bad;
                  end case;
               end;
            end if;
         end loop;
         if R.I > R.Length then
            Bad;
         end if;
         R.I := R.I + 1;
         return To_String (O);
      end Read_String;

      function Read_Integer (R : in out Reader) return Long_Long_Integer is
         Start : Positive;
      begin
         WS (R);
         Start := R.I;
         if R.I <= R.Length and then R.T (R.I) = '-' then
            R.I := R.I + 1;
         end if;
         while R.I <= R.Length and then R.T (R.I) in '0' .. '9' loop
            R.I := R.I + 1;
         end loop;
         return Long_Long_Integer'Value (R.T (Start .. R.I - 1));
      exception
         when Constraint_Error =>
            Bad;
            return 0;
      end Read_Integer;

      procedure Skip (R : in out Reader) is
      begin
         WS (R);
         if R.I > R.Length then
            Bad;
         end if;
         case R.T (R.I) is
            when '"' =>
               declare
                  Discard : constant String := Read_String (R);
                  pragma Unreferenced (Discard);
               begin
                  null;
               end;
            when '{' | '[' =>
               declare
                  Close : constant Character := (if R.T (R.I) = '{' then '}' else ']');
                  First : Boolean := True;
               begin
                  R.I := R.I + 1;
                  while not Peek (R, Close) loop
                     if not First then
                        Expect (R, ',');
                     end if;
                     First := False;
                     if Close = '}' then
                        declare
                           Discard : constant String := Read_String (R);
                           pragma Unreferenced (Discard);
                        begin
                           Expect (R, ':');
                        end;
                     end if;
                     Skip (R);
                  end loop;
                  Expect (R, Close);
               end;
            when others =>
               if not (Literal (R, "true") or else Literal (R, "false")
                       or else Literal (R, "null"))
               then
                  declare
                     Start : constant Positive := R.I;
                  begin
                     while R.I <= R.Length
                       and then R.T (R.I) in '+' | '-' | '.' | '0' .. '9' | 'e' | 'E'
                     loop
                        R.I := R.I + 1;
                     end loop;
                     if R.I = Start then
                        Bad;
                     end if;
                  end;
               end if;
         end case;
      end Skip;
   end Licence_Reader;

   function Read_Licence_JSON (Licence_S : String) return Offline_Licence is
      use Licence_Reader;
      R     : Reader (Licence_S'Length);
      Out_L : Offline_Licence;
      First : Boolean := True;
   begin
      R.T := Licence_S;
      Expect (R, '{');
      while not Peek (R, '}') loop
         if not First then
            Expect (R, ',');
         end if;
         First := False;
         declare
            Key : constant String := Read_String (R);
         begin
            Expect (R, ':');
            if Key = "issued_at" then
               Out_L.Issued_At := Read_Integer (R);
            elsif Key = "expires_at" then
               Out_L.Expires_At := Read_Integer (R);
            elsif Key = "quantity" then
               if not Literal (R, "null") then
                  Out_L.Has_Quantity := True;
                  Out_L.Quantity := Interfaces.Integer_32 (Read_Integer (R));
               end if;
            elsif Key = "max_activations" then
               if not Literal (R, "null") then
                  Out_L.Has_Max_Activations := True;
                  Out_L.Max_Activations := Interfaces.Integer_32 (Read_Integer (R));
               end if;
            elsif Key = "scope" then
               if not Literal (R, "null") then
                  Out_L.Has_Scope := True;
                  Expect (R, '[');
                  while not Peek (R, ']') loop
                     if not Out_L.Scope.Is_Empty then
                        Expect (R, ',');
                     end if;
                     Out_L.Scope.Append (Read_String (R));
                  end loop;
                  Expect (R, ']');
               end if;
            elsif Key = "metadata" then
               Expect (R, '{');
               while not Peek (R, '}') loop
                  if not Out_L.Metadata.Is_Empty then
                     Expect (R, ',');
                  end if;
                  declare
                     K : constant String := Read_String (R);
                  begin
                     Expect (R, ':');
                     Out_L.Metadata.Include (K, Read_String (R));
                  end;
               end loop;
               Expect (R, '}');
            elsif Key = "kid" then
               Out_L.Kid := To_Unbounded_String (Read_String (R));
            elsif Key = "license_id" then
               Out_L.License_Id := To_Unbounded_String (Read_String (R));
            elsif Key = "license_key_hash" then
               Out_L.License_Key_Hash := To_Unbounded_String (Read_String (R));
            elsif Key = "tenant_id" then
               Out_L.Tenant_Id := To_Unbounded_String (Read_String (R));
            elsif Key = "product_slug" then
               Out_L.Product_Slug := To_Unbounded_String (Read_String (R));
            elsif Key = "plan_slug" then
               Out_L.Plan_Slug := To_Unbounded_String (Read_String (R));
            elsif Key = "tier" then
               Out_L.Tier := To_Unbounded_String (Read_String (R));
            else
               Skip (R);
            end if;
         end;
      end loop;
      Expect (R, '}');
      return Out_L;
   end Read_Licence_JSON;

   function Verify_Offline_Token
     (Envelope     : String;
      Kids         : String_Vector;
      Pubkeys_B64  : String_Vector;
      Product_Slug : String;
      Now_Unix     : Long_Long_Integer) return Offline_Licence
   is
      N         : constant Natural := Natural (Kids.Length);
      Kids_Arr  : chars_ptr_array (1 .. size_t (N));
      Keys_Arr  : chars_ptr_array (1 .. size_t (N));
      Slug_C    : chars_ptr;
      Licence   : aliased chars_ptr := Null_Ptr;
      Reason    : aliased chars_ptr := Null_Ptr;
      Err       : aliased chars_ptr := Null_Ptr;
      Kids_Addr : System.Address := System.Null_Address;
      Keys_Addr : System.Address := System.Null_Address;
      Env_Addr  : System.Address := System.Null_Address;
      RC        : Interfaces.C.int;
   begin
      if Natural (Pubkeys_B64.Length) /= N then
         raise Sawabona_Error with "Kids and Pubkeys_B64 must have the same length";
      end if;
      for I in 1 .. N loop
         Kids_Arr (size_t (I)) := New_String (Kids (I));
         Keys_Arr (size_t (I)) := New_String (Pubkeys_B64 (I));
      end loop;
      if N > 0 then
         Kids_Addr := Kids_Arr (1)'Address;
         Keys_Addr := Keys_Arr (1)'Address;
      end if;
      if Envelope'Length > 0 then
         Env_Addr := Envelope (Envelope'First)'Address;
      end if;
      Slug_C := New_String (Product_Slug);

      RC := C_Verify_Offline_Token
        (Env_Addr, size_t (Envelope'Length), Kids_Addr, Keys_Addr, size_t (N),
         Slug_C, Interfaces.C.long_long (Now_Unix),
         Licence'Access, Reason'Access, Err'Access);

      Free (Slug_C);
      for I in 1 .. N loop
         Free (Kids_Arr (size_t (I)));
         Free (Keys_Arr (size_t (I)));
      end loop;

      declare
         Licence_S : constant String := To_String (To_Str (Licence));
         Reason_S  : constant String := To_String (To_Str (Reason));
         Err_S     : constant String := To_String (To_Str (Err));
      begin
         if Licence /= Null_Ptr then C_String_Free (Licence); end if;
         if Reason /= Null_Ptr then C_String_Free (Reason); end if;
         if Err /= Null_Ptr then C_String_Free (Err); end if;

         if RC = SDK_ERR_INVALID then
            raise Offline_Token_Refused with Reason_S & ": " & Err_S;
         elsif RC /= SDK_OK then
            raise Sawabona_Error
              with (if Err_S = "" then "offline token verification failed" else Err_S);
         end if;

         return Read_Licence_JSON (Licence_S);
      end;
   end Verify_Offline_Token;

   procedure Create (C : in out Client; Cfg : Config) is
      Cc  : aliased C_Config;
      Err : aliased chars_ptr := Null_Ptr;
   begin
      Cc.Server_URL   := New_String (To_String (Cfg.Server_URL));
      Cc.License_Key  := New_String (To_String (Cfg.License_Key));
      Cc.Product_Slug := New_String (To_String (Cfg.Product_Slug));
      Cc.Tenant_Id    := Null_Ptr;  --  unused by the C SDK; kept for its layout
      Cc.Cache_Dir    := (if Cfg.Cache_Dir = Null_Unbounded_String then Null_Ptr
                          else New_String (To_String (Cfg.Cache_Dir)));
      Cc.Offline_Grace_Hours := Interfaces.C.int (Cfg.Offline_Grace_Hours);
      Cc.Retry_Attempts      := Interfaces.C.int (Cfg.Retry_Attempts);
      Cc.Timeout_Seconds     := Interfaces.C.int (Cfg.Timeout_Seconds);
      Cc.Enable_Telemetry    := 0;   --  unused by the C SDK; kept for its layout

      declare
         N        : constant Natural := Natural (Cfg.Trusted_Kids.Length);
         Kids_Arr : chars_ptr_array (1 .. size_t (N));
         Keys_Arr : chars_ptr_array (1 .. size_t (N));
      begin
         for I in 1 .. N loop
            Kids_Arr (size_t (I)) := New_String (Cfg.Trusted_Kids (I));
            Keys_Arr (size_t (I)) := New_String (Cfg.Trusted_Pubkeys (I));
         end loop;
         if N > 0 then
            Cc.Trusted_Kids        := Kids_Arr (1)'Address;
            Cc.Trusted_Pubkeys_B64 := Keys_Arr (1)'Address;
         else
            Cc.Trusted_Kids        := System.Null_Address;
            Cc.Trusted_Pubkeys_B64 := System.Null_Address;
         end if;
         Cc.Trusted_Keys_Count         := size_t (N);
         Cc.Allow_Unsigned_Fallback := (if Cfg.Allow_Unsigned_Fallback then 1 else 0);
         --  Initialise the two tail ints BEFORE calling into C — no
         --  uninitialised values may reach sawabona_client_new.
         Cc.Require_Signed :=
           (case Cfg.Require_Signed is
               when Auto             => 0,
               when Required         => 1,
               when Unsigned_Allowed => -1);
         Cc.Allow_Insecure_Offline_Cache :=
           (if Cfg.Allow_Insecure_Offline_Cache then 1 else 0);
         Cc.Allow_Insecure_Http :=
           (if Cfg.Allow_Insecure_Http then 1 else 0);

         C.Handle := C_Client_New (Cc'Access, Err'Access);

         --  The C side deep-copies all arrays/strings; free our temporaries.
         for I in 1 .. N loop
            Free (Kids_Arr (size_t (I)));
            Free (Keys_Arr (size_t (I)));
         end loop;
      end;

      Free (Cc.Server_URL); Free (Cc.License_Key); Free (Cc.Product_Slug);
      if Cc.Cache_Dir /= Null_Ptr then Free (Cc.Cache_Dir); end if;

      if C.Handle = System.Null_Address then
         declare
            Msg : constant Unbounded_String := To_Str (Err);
         begin
            if Err /= Null_Ptr then C_String_Free (Err); end if;
            raise Sawabona_Error
              with (if Msg = Null_Unbounded_String then "client construction failed"
                    else To_String (Msg));
         end;
      end if;
   end Create;

   procedure Close (C : in out Client) is
   begin
      if C.Handle /= System.Null_Address then
         C_Client_Free (C.Handle);
         C.Handle := System.Null_Address;
      end if;
   end Close;

   function Validate (C : Client) return Validation is
      --  Default-initialise so C_Validation_Free never frees wild pointers if
      --  the C SDK returns on a null handle without populating the record.
      V   : aliased C_Validation :=
              (Valid        => 0,
               Status       => Null_Ptr,
               Token        => Null_Ptr,
               Features     => null,
               Features_Len => 0,
               Source       => Null_Ptr,
               Plan         => Null_Ptr,
               Tier         => Null_Ptr,
               Plan_Name    => Null_Ptr,
               Device_Count => 0,
               Device_Limit => 0,
               Refusal_Reason => Null_Ptr,
               Refusal_Status => 0);
      Err : aliased chars_ptr := Null_Ptr;
      RC  : Interfaces.C.int;
      Result : Validation;
   begin
      RC := C_Validate (C.Handle, V'Access, Err'Access);
      if RC = SDK_ERR_INVALID then
         declare
            Msg : constant Unbounded_String := To_Str (Err);
            --  Read BEFORE the free: C_Validation_Free zeroes the record.
            Code : constant Unbounded_String := To_Str (V.Refusal_Reason);
         begin
            if Err /= Null_Ptr then C_String_Free (Err); end if;
            C_Validation_Free (V'Access);
            --  Code first, then ": ", then the sentence — the shape Refusal_Code
            --  reads. Without a code the message is the sentence alone, so a
            --  caller cannot mistake an absent code for one.
            if Length (Code) > 0 then
               raise License_Invalid
                 with To_String (Code) & ": " & To_String (Msg);
            else
               raise License_Invalid with To_String (Msg);
            end if;
         end;
      elsif RC /= SDK_OK then
         declare
            Msg : constant Unbounded_String := To_Str (Err);
         begin
            if Err /= Null_Ptr then C_String_Free (Err); end if;
            C_Validation_Free (V'Access);
            raise Sawabona_Error
              with (if Msg = Null_Unbounded_String then "validation failed"
                    else To_String (Msg));
         end;
      end if;
      if Err /= Null_Ptr then C_String_Free (Err); end if;

      Result.Valid        := V.Valid /= 0;
      Result.Status       := To_Str (V.Status);
      Result.Token        := To_Str (V.Token);
      Result.Source       := To_Str (V.Source);
      Result.Plan         := To_Str (V.Plan);
      Result.Tier         := To_Str (V.Tier);
      Result.Plan_Name    := To_Str (V.Plan_Name);
      Result.Device_Count := Long_Integer (V.Device_Count);
      Result.Device_Limit := Long_Integer (V.Device_Limit);

      if V.Features_Len > 0 and then V.Features /= null then
         declare
            Arr : constant chars_ptr_array :=
              CP.Value (V.Features, ptrdiff_t (V.Features_Len));
         begin
            for I in Arr'Range loop
               if Arr (I) /= Null_Ptr then
                  Result.Features.Append (Value (Arr (I)));
               end if;
            end loop;
         end;
      end if;

      C_Validation_Free (V'Access);
      return Result;
   end Validate;

   function Track_Usage
     (C : Client; Event_Type : String; Quantity : Long_Integer := 1;
      Metadata_JSON : String := "") return Usage
   is
      --  Default-initialise so C_Usage_Free never frees wild pointers if the
      --  C SDK returns on a null handle without populating the record.
      U   : aliased C_Usage :=
              (Status        => Null_Ptr,
               Message       => Null_Ptr,
               Current_Usage => 0,
               Usage_Limit   => 0);
      Err : aliased chars_ptr := Null_Ptr;
      RC  : Interfaces.C.int;
      ET  : chars_ptr := New_String (Event_Type);
      MD  : chars_ptr := (if Metadata_JSON = "" then Null_Ptr else New_String (Metadata_JSON));
      Result : Usage;
   begin
      RC := C_Track_Usage (C.Handle, ET, Interfaces.C.long (Quantity), MD, U'Access, Err'Access);
      Free (ET);
      if MD /= Null_Ptr then Free (MD); end if;

      if RC /= SDK_OK and then RC /= SDK_ERR_USAGE then
         declare
            Msg : constant Unbounded_String := To_Str (Err);
         begin
            if Err /= Null_Ptr then C_String_Free (Err); end if;
            C_Usage_Free (U'Access);
            raise Sawabona_Error
              with (if Msg = Null_Unbounded_String then "usage tracking failed"
                    else To_String (Msg));
         end;
      end if;
      if Err /= Null_Ptr then C_String_Free (Err); end if;

      Result.Status        := To_Str (U.Status);
      Result.Message       := To_Str (U.Message);
      Result.Current_Usage := Long_Integer (U.Current_Usage);
      Result.Usage_Limit   := Long_Integer (U.Usage_Limit);
      C_Usage_Free (U'Access);
      return Result;
   end Track_Usage;

   function Check_Quota
     (C : Client; Event_Type : String; Quantity : Long_Integer := 1) return Boolean
   is
      ET : chars_ptr := New_String (Event_Type);
      R  : Interfaces.C.int;
   begin
      R := C_Check_Quota (C.Handle, ET, Interfaces.C.long (Quantity));
      Free (ET);
      return R /= 0;
   end Check_Quota;

   function Has_Feature (C : Client; Feature : String) return Boolean is
      F : chars_ptr := New_String (Feature);
      R : Interfaces.C.int;
   begin
      R := C_Has_Feature (C.Handle, F);
      Free (F);
      return R /= 0;
   end Has_Feature;

   function Trusts_Kid (C : Client; Kid : String) return Boolean is
      K : chars_ptr := New_String (Kid);
      R : Interfaces.C.int;
   begin
      R := C_Client_Trusts_Kid (C.Handle, K);
      Free (K);
      return R /= 0;
   end Trusts_Kid;

   procedure Invalidate_Cache (C : Client) is
   begin
      if C_Invalidate_Cache (C.Handle) /= 0 then
         raise Sawabona_Error with
           "the licence was dropped, but its cache files could not be removed: "
           & Cache_Cleanup_Error (C);
      end if;
   end Invalidate_Cache;

   function Cache_Cleanup_Error (C : Client) return String is
      P : constant chars_ptr := C_Cache_Cleanup_Error (C.Handle);
   begin
      if P = Null_Ptr then
         return "";
      end if;
      return Value (P);
   end Cache_Cleanup_Error;

   function Refusal_Code (Message : String) return String is
      --  A code is lowercase letters and underscores, so the first ": " both
      --  ends it and cannot appear inside it. A message with no separator, or
      --  one whose head is not a code, has none: returning "" is the honest
      --  answer, and better than a caller branching on half a sentence.
   begin
      for I in Message'First .. Message'Last - 1 loop
         if Message (I) = ':' and then Message (I + 1) = ' ' then
            declare
               Head : constant String := Message (Message'First .. I - 1);
            begin
               if Head'Length = 0 then
                  return "";
               end if;
               for J in Head'Range loop
                  if Head (J) not in 'a' .. 'z' and then Head (J) /= '_' then
                     return "";
                  end if;
               end loop;
               return Head;
            end;
         end if;
      end loop;
      return "";
   end Refusal_Code;

end Sawabona;
