--  Direct binding to the proof kernel's C ABI (libsawabona_proof_ffi), used for
--  the cross-implementation KAT. The full client goes through the C SDK
--  (see package Sawabona); this is only the raw proof entry point.

with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces;

package Sawabona_Proof_FFI is

   --  Compute the geometric proof. GPV is empty when Require_GPV is False.
   --  Raises Sawabona.Sawabona_Error on failure.
   --
   --  No Target_Set: the figure family is derived from the bootstrap secret
   --  inside the kernel, on both sides -- nothing announces it.
   procedure Compute_Proof
     (License_Key   : String;
      Device_Hash   : String;
      Challenge_Id  : String;
      Seed          : Interfaces.Unsigned_64;
      Ops_JSON      : String;
      Require_GPV   : Boolean;
      Proof_B64     : out Unbounded_String;
      GPV_B64       : out Unbounded_String);

end Sawabona_Proof_FFI;
