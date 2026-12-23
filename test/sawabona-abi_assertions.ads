--  TEST-ONLY child package. It is NOT part of the production Sawabona SDK: it
--  imports helper symbols (sawabona_abi_sizeof_config / sawabona_abi_offset_*)
--  that are defined ONLY in test/abi_probe.c. Because it is a child of Sawabona
--  it can see the private-part C_Config mirror and assert that mirror still
--  matches the C `sawabona_config` struct byte-for-byte — WITHOUT the production
--  package ever referencing a test-only symbol. Compile it only under the test
--  build (test/ on the source path); never link it into a production build.
package Sawabona.Abi_Assertions is

   --  True iff the production C_Config mirror has the exact byte size and field
   --  offsets of the C `sawabona_config` struct it is passed to. Compares
   --  against sizeof/offsetof reported by the linked C probe (test/abi_probe.c),
   --  so it fails if the Ada mirror ever drifts from the C header again.
   function Layout_Ok return Boolean;

   --  True iff the production C_Validation mirror has the exact byte size and
   --  field offsets of the C `sawabona_validation` struct it is populated from.
   --  Unlike C_Config, this struct is read back FROM C, so drift is silent: the
   --  fields after the drift point decode as each other's values (plan_name
   --  returning the tier, device counts reading pointer bits) with no crash and
   --  no diagnostic.
   function Validation_Layout_Ok return Boolean;

end Sawabona.Abi_Assertions;
