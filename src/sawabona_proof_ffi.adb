with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings;  use Interfaces.C.Strings;
with Sawabona;

package body Sawabona_Proof_FFI is

   function C_Compute_Proof
     (License_Key   : chars_ptr;
      Device_Hash   : chars_ptr;
      Challenge_Id  : chars_ptr;
      --  The C ABI declares seed as uint64_t. unsigned_long is only 32-bit on
      --  LLP64 (Windows) and would truncate the seed; unsigned_long_long is
      --  guaranteed >= 64-bit.
      Seed          : Interfaces.C.unsigned_long_long;
      Ops_JSON      : chars_ptr;
      Proof_Version : Interfaces.C.unsigned_char;
      Require_GPV   : Interfaces.C.int;
      Out_Proof     : access chars_ptr;
      Out_GPV       : access chars_ptr;
      Out_Err       : access chars_ptr) return Interfaces.C.int
     --  The parameter list must match sawabona-proof-ffi/include/
     --  sawabona_proof.h exactly. Convention C carries no signature into the
     --  shared object: an extra parameter here shifts every one after it. When
     --  Target_Set -- number 7 of 11 -- was removed from the ABI, this passed
     --  Require_GPV (an int) where the callee expected Out_Proof (a char **)
     --  and the callee wrote a pointer to address 0 or 1.
     --
     --  The _v2 suffix is the ABI generation: a stale name fails to bind at
     --  link time instead.
     with Import => True, Convention => C,
          External_Name => "sawabona_compute_proof_v2";

   --  ABI generation of the linked library; a diagnostic, not the guard.
   function C_ABI_Version return Interfaces.C.unsigned
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_version";

   procedure C_String_Free (S : chars_ptr)
     with Import => True, Convention => C, External_Name => "sawabona_string_free";

   --  Read a kernel-owned C string into Ada and free it; "" when null.
   function Take (P : chars_ptr) return Unbounded_String is
   begin
      if P = Null_Ptr then
         return Null_Unbounded_String;
      end if;
      declare
         S : constant String := Value (P);
      begin
         C_String_Free (P);
         return To_Unbounded_String (S);
      end;
   end Take;

   procedure Compute_Proof
     (License_Key   : String;
      Device_Hash   : String;
      Challenge_Id  : String;
      Seed          : Interfaces.Unsigned_64;
      Ops_JSON      : String;
      Require_GPV   : Boolean;
      Proof_B64     : out Unbounded_String;
      GPV_B64       : out Unbounded_String)
   is
      LK : chars_ptr := New_String (License_Key);
      DH : chars_ptr := New_String (Device_Hash);
      CI : chars_ptr := New_String (Challenge_Id);
      OJ : chars_ptr := New_String (Ops_JSON);
      Out_Proof : aliased chars_ptr := Null_Ptr;
      Out_GPV   : aliased chars_ptr := Null_Ptr;
      Out_Err   : aliased chars_ptr := Null_Ptr;
      RC : Interfaces.C.int;
      Err : Unbounded_String;
   begin
      RC := C_Compute_Proof
        (LK, DH, CI,
         Interfaces.C.unsigned_long_long (Seed), OJ,
         Interfaces.C.unsigned_char (1),
         (if Require_GPV then 1 else 0),
         Out_Proof'Access, Out_GPV'Access, Out_Err'Access);
      Free (LK); Free (DH); Free (CI); Free (OJ);

      Proof_B64 := Take (Out_Proof);
      GPV_B64   := Take (Out_GPV);
      Err       := Take (Out_Err);

      if RC /= 0 then
         raise Sawabona.Sawabona_Error
           with (if Err = Null_Unbounded_String then "proof computation failed"
                 else To_String (Err));
      end if;
   end Compute_Proof;

end Sawabona_Proof_FFI;
