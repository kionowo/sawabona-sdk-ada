with Interfaces.C; use Interfaces.C;
with System;

package body Sawabona.Abi_Assertions is

   --  ABI conformance probe (C helper, compiled with the test only).
   --  sizeof/offsetof of the real sawabona_config, straight from the C header,
   --  so Layout_Ok fails the moment the Ada C_Config mirror drifts.
   function C_Abi_Sizeof_Config return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_sizeof_config";

   function C_Abi_Off_Allow_Unsigned_Fallback return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_offset_allow_unsigned_fallback";

   function C_Abi_Off_Require_Signed return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_offset_require_signed";

   function C_Abi_Off_Allow_Insecure_Offline_Cache return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_offset_allow_insecure_offline_cache";

   function C_Abi_Off_Allow_Insecure_Http return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_offset_allow_insecure_http";

   function C_Abi_Sizeof_Validation return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_sizeof_validation";

   function C_Abi_Off_Plan return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_offset_plan";

   function C_Abi_Off_Tier return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_offset_tier";

   function C_Abi_Off_Plan_Name return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_offset_plan_name";

   function C_Abi_Off_Device_Count return size_t
     with Import => True, Convention => C,
          External_Name => "sawabona_abi_offset_device_count";

   function Layout_Ok return Boolean is
      Cc : C_Config;              --  the production private-part mirror
      pragma Warnings (Off, Cc);  --  read only for component offsets
   begin
      return
        size_t (C_Config'Object_Size / System.Storage_Unit) = C_Abi_Sizeof_Config
        and then size_t (Cc.Allow_Unsigned_Fallback'Position)
                   = C_Abi_Off_Allow_Unsigned_Fallback
        and then size_t (Cc.Require_Signed'Position)
                   = C_Abi_Off_Require_Signed
        and then size_t (Cc.Allow_Insecure_Offline_Cache'Position)
                   = C_Abi_Off_Allow_Insecure_Offline_Cache
        and then size_t (Cc.Allow_Insecure_Http'Position)
                   = C_Abi_Off_Allow_Insecure_Http;
   end Layout_Ok;

   function Validation_Layout_Ok return Boolean is
      Cv : C_Validation;          --  the production private-part mirror
      pragma Warnings (Off, Cv);  --  read only for component offsets
   begin
      --  Plan_Name and Device_Count are checked as well as Tier: they are what
      --  a mis-placed Tier would shift, and checking only the new field would
      --  miss exactly the damage the new field can cause.
      return
        size_t (C_Validation'Object_Size / System.Storage_Unit)
          = C_Abi_Sizeof_Validation
        and then size_t (Cv.Plan'Position) = C_Abi_Off_Plan
        and then size_t (Cv.Tier'Position) = C_Abi_Off_Tier
        and then size_t (Cv.Plan_Name'Position) = C_Abi_Off_Plan_Name
        and then size_t (Cv.Device_Count'Position) = C_Abi_Off_Device_Count;
   end Validation_Layout_Ok;

end Sawabona.Abi_Assertions;
