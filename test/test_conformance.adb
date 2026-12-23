--  The shared conformance vectors, run against this SDK.
--
--  Every Sawabona SDK runs the same file — the engine's
--  `tests/conformance/sawabona-sdk/vectors.json`. `SAWABONA_VECTORS` points at
--  it for a CI job that lays the repositories out differently.
--
--  The mock engine is the C suite's test/conformance_mock.c, the same
--  arrangement test_replay and test_transplant already use: this SDK delegates
--  the exchange to the C SDK, so one forked engine serves the C, C++ and Ada
--  suites and each drives its OWN public Validate.
--
--  Every case comes FROM the vectors. Ada has no JSON reader in this SDK, so
--  the shared mock reads the file for it: the licence-key binding (both key
--  cases, their envelopes sealed and the cache primed), and — through the
--  sawabona_conformance_proof_* and _refusal_* accessors — the proof-version
--  challenge and every refusal's status, body and expected reason. Nothing is
--  typed in here: a copy goes stale the day the vectors move.
--
--  The binding digest itself is derived inside the C SDK and not exported; it
--  is compared through what it is FOR — only the envelope for our key may be
--  accepted, and a good cache is not served in place of the refusal.

with Ada.Command_Line;
with Ada.Exceptions;        use Ada.Exceptions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Interfaces.C;          use Interfaces.C;
with Interfaces.C.Strings; use type Interfaces.C.Strings.chars_ptr;
with Sawabona;

procedure Test_Conformance is

   package CS renames Interfaces.C.Strings;

   --  The C suite's observer. Reading the vectors, forking the engine and
   --  reporting what was submitted all live there, so the three suites cannot
   --  disagree about what was served.
   function Conformance_Vectors (Where : access CS.chars_ptr) return CS.chars_ptr
     with Import, Convention => C, External_Name => "sawabona_conformance_vectors";

   function Conformance_Start
     (Challenge_Json : CS.chars_ptr; Validate_Status : int;
      Validate_Json : CS.chars_ptr) return int
     with Import, Convention => C, External_Name => "sawabona_conformance_start";

   function Conformance_Submitted return CS.chars_ptr
     with Import, Convention => C, External_Name => "sawabona_conformance_submitted";

   procedure Conformance_Stop
     with Import, Convention => C, External_Name => "sawabona_conformance_stop";

   --  The proof-version and refusal-code cases, read out of the vectors by the
   --  C suite's mock: this SDK has no JSON reader, and a copy typed in here
   --  would go stale the day the vectors move.
   function Cases_Load return int
     with Import, Convention => C, External_Name => "sawabona_conformance_cases_load";

   procedure Cases_Unload
     with Import, Convention => C, External_Name => "sawabona_conformance_cases_unload";

   function Proof_Challenge return CS.chars_ptr
     with Import, Convention => C,
          External_Name => "sawabona_conformance_proof_challenge";

   function Proof_Version_Used return int
     with Import, Convention => C,
          External_Name => "sawabona_conformance_proof_version_used";

   function Refusal_Challenge return CS.chars_ptr
     with Import, Convention => C,
          External_Name => "sawabona_conformance_refusal_challenge";

   function Refusal_Count return int
     with Import, Convention => C,
          External_Name => "sawabona_conformance_refusal_count";

   function Refusal_Status (I : int) return int
     with Import, Convention => C,
          External_Name => "sawabona_conformance_refusal_status";

   function Refusal_Body (I : int) return CS.chars_ptr
     with Import, Convention => C,
          External_Name => "sawabona_conformance_refusal_body";

   function Refusal_Reason (I : int) return CS.chars_ptr
     with Import, Convention => C,
          External_Name => "sawabona_conformance_refusal_reason";

   --  The licence-key binding scenario, also the C suite's (see
   --  conformance_mock.h for the order of the calls).
   function Binding_Start (Case_Name, Dir : CS.chars_ptr) return int
     with Import, Convention => C,
          External_Name => "sawabona_conformance_binding_start";

   function Binding_License_Key return CS.chars_ptr
     with Import, Convention => C,
          External_Name => "sawabona_conformance_binding_license_key";

   function Binding_Product return CS.chars_ptr
     with Import, Convention => C,
          External_Name => "sawabona_conformance_binding_product";

   function Binding_Kid return CS.chars_ptr
     with Import, Convention => C,
          External_Name => "sawabona_conformance_binding_kid";

   function Binding_Pubkey return CS.chars_ptr
     with Import, Convention => C,
          External_Name => "sawabona_conformance_binding_pubkey";

   procedure Binding_Observe
     (Valid, Refused : int; Source, Features : CS.chars_ptr)
     with Import, Convention => C,
          External_Name => "sawabona_conformance_binding_observe";

   function Binding_Finish return int
     with Import, Convention => C,
          External_Name => "sawabona_conformance_binding_finish";

   Cache_Dir : constant String := "/tmp/sawabona-ada-conformance-cache";
   Fails     : Natural := 0;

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

   function Contains (Haystack, Needle : String) return Boolean is
     (Ada.Strings.Fixed.Index (Haystack, Needle) > 0);

   function Client_Config (Port : int) return Sawabona.Config is
      Cfg : Sawabona.Config;
   begin
      Cfg.Server_URL := To_Unbounded_String
        ("http://127.0.0.1:" & Ada.Strings.Fixed.Trim (int'Image (Port), Ada.Strings.Both));
      Cfg.License_Key := To_Unbounded_String ("CONFORMANCE");
      Cfg.Product_Slug := To_Unbounded_String ("conformance");
      Cfg.Cache_Dir := To_Unbounded_String (Cache_Dir);
      Cfg.Retry_Attempts := 1;
      Cfg.Timeout_Seconds := 5;
      Cfg.Allow_Unsigned_Fallback := True;
      Cfg.Allow_Insecure_Http := True;   --  a loopback mock engine
      return Cfg;
   end Client_Config;

   --  The challenge says which version of the exchange is running.
   --
   --  Two shapes are correct — answer in that version, or refuse BECAUSE of it.
   --  The third, answering silently in the version the client was built with, is
   --  a protocol upgrade reported to the customer as an invalid licence.
   procedure Proof_Version_Reaches_The_Proof is
      --  The challenge and the version come from the vectors. The engine's
      --  answer to the proof is the first refusal the vectors carry: this case
      --  is about what was SUBMITTED, and any refusal ends the exchange there.
      Wanted      : constant String :=
        Ada.Strings.Fixed.Trim (int'Image (Proof_Version_Used), Ada.Strings.Both);
      C_Challenge : CS.chars_ptr := CS.New_String (CS.Value (Proof_Challenge));
      C_Refused   : CS.chars_ptr := CS.New_String (CS.Value (Refusal_Body (0)));
      Port        : int;
      Refusal     : Unbounded_String;
      Cl          : Sawabona.Client;
   begin
      Put_Line ("the advertised proof version reaches the proof, or is why it refused:");
      Port := Conformance_Start (C_Challenge, Refusal_Status (0), C_Refused);
      CS.Free (C_Challenge);
      CS.Free (C_Refused);
      if Port < 0 then
         Check (False, "the mock engine started");
         return;
      end if;

      begin
         Sawabona.Create (Cl, Client_Config (Port));
         declare
            Ignored : constant Sawabona.Validation := Sawabona.Validate (Cl);
            pragma Unreferenced (Ignored);
         begin
            null;
         end;
         Sawabona.Close (Cl);
      exception
         when E : others =>
            Refusal := To_Unbounded_String (Exception_Message (E));
      end;

      declare
         Submitted : constant String := CS.Value (Conformance_Submitted);
         Said      : constant String := To_String (Refusal);
      begin
         if Contains (Submitted, "proof_version") then
            Check (Contains (Submitted, """proof_version"":" & Wanted),
                   "the submitted proof names the advertised version " & Wanted);
         else
            Check (Contains (Said, "proof") or else Contains (Said, "version")
                     or else Contains (Said, "upgrade"),
                   "no proof carried the advertised version, and the refusal " &
                   "says why: " & Said);
         end if;
      end;
      Conformance_Stop;
   end Proof_Version_Reaches_The_Proof;

   --  license_expired, license_revoked and license_pending_activation share
   --  HTTP 400 and call for three different actions. An SDK that drops the code
   --  leaves one sentence for all three; one that invents "unknown" gives a
   --  client a branch the engine never reaches.
   --
   --  Every status, body and expected reason is the vectors', one response at
   --  a time, so a response added to the file is a response this suite runs.
   procedure Refusal_Code_Reaches_The_Public_Error is
   begin
      Put_Line ("every engine refusal code reaches the public error:");
      Check (Refusal_Count > 0, "the vectors carry refusal responses");
      for I in 0 .. Refusal_Count - 1 loop
         declare
            Status      : constant int := Refusal_Status (I);
            Reason_Ptr  : constant CS.chars_ptr := Refusal_Reason (I);
            --  Null in the vectors: the engine sent no code, and none may be
            --  invented. The SDK reports that as an empty code.
            Wanted      : constant String :=
              (if Reason_Ptr = CS.Null_Ptr then "" else CS.Value (Reason_Ptr));
            C_Challenge : CS.chars_ptr := CS.New_String (CS.Value (Refusal_Challenge));
            C_Body      : CS.chars_ptr := CS.New_String (CS.Value (Refusal_Body (I)));
            Port        : int;
            Got         : Unbounded_String;
            Refused     : Boolean := False;
            Other       : Unbounded_String;
            Cl          : Sawabona.Client;
         begin
            Port := Conformance_Start (C_Challenge, Status, C_Body);
            CS.Free (C_Challenge);
            CS.Free (C_Body);
            if Port < 0 then
               Check (False, "the mock engine started");
            else
               begin
                  Sawabona.Create (Cl, Client_Config (Port));
                  declare
                     Ignored : constant Sawabona.Validation := Sawabona.Validate (Cl);
                     pragma Unreferenced (Ignored);
                  begin
                     null;
                  end;
                  Sawabona.Close (Cl);
               exception
                  when E : Sawabona.License_Invalid =>
                     Refused := True;
                     Got := To_Unbounded_String
                       (Sawabona.Refusal_Code (Exception_Message (E)));
                  when E : others =>
                     Other := To_Unbounded_String (Exception_Message (E));
               end;

               if not Refused then
                  Check (False, "status" & int'Image (Status) &
                         ": no License_Invalid was raised (" & To_String (Other) & ")");
               else
                  Check (To_String (Got) = Wanted,
                         "status" & int'Image (Status) & ": reason " &
                         (if To_String (Got) = "" then "null" else To_String (Got)) &
                         ", the vectors expect " &
                         (if Wanted = "" then "null" else Wanted));
               end if;
               Conformance_Stop;
            end if;
         end;
      end loop;
   end Refusal_Code_Reaches_The_Public_Error;

   --  The licence-key binding, through the Ada Validate and its own
   --  License_Invalid. The scenario and its checks are the shared mock's; what
   --  is ours is the call. `Dir` is the case's own cache directory, so the
   --  entry the scenario primes is the only one there.
   procedure Key_Binding (Case_Name : String; Dir : String) is
      C_Case : CS.chars_ptr := CS.New_String (Case_Name);
      C_Dir  : CS.chars_ptr := CS.New_String (Dir);
      Port   : int;
      Cl     : Sawabona.Client;
      Cfg    : Sawabona.Config;
   begin
      Put_Line (Case_Name & ":");
      Port := Binding_Start (C_Case, C_Dir);
      CS.Free (C_Case);
      CS.Free (C_Dir);
      if Port >= 0 then
         Cfg := Client_Config (Port);
         Cfg.License_Key := To_Unbounded_String (CS.Value (Binding_License_Key));
         Cfg.Product_Slug := To_Unbounded_String (CS.Value (Binding_Product));
         Cfg.Cache_Dir := To_Unbounded_String (Dir);
         --  Pinned, and strict: the envelope is what is under test.
         Cfg.Allow_Unsigned_Fallback := False;
         Cfg.Trusted_Kids.Append (CS.Value (Binding_Kid));
         Cfg.Trusted_Pubkeys.Append (CS.Value (Binding_Pubkey));
         begin
            Sawabona.Create (Cl, Cfg);
            --  Once while the engine is down, once against the envelope.
            for Call in 1 .. 2 loop
               declare
                  Valid, Refused   : Boolean := False;
                  Source, Features : Unbounded_String;
                  C_Source, C_Features : CS.chars_ptr;
               begin
                  begin
                     declare
                        V : constant Sawabona.Validation := Sawabona.Validate (Cl);
                     begin
                        Valid := V.Valid;
                        Source := V.Source;
                        for F of V.Features loop
                           if Length (Features) > 0 then
                              Append (Features, ",");
                           end if;
                           Append (Features, F);
                        end loop;
                     end;
                  exception
                     when Sawabona.License_Invalid =>
                        Refused := True;
                     when others =>
                        --  Neither valid nor refused: the checks say which
                        --  was owed.
                        null;
                  end;
                  C_Source := CS.New_String (To_String (Source));
                  C_Features := CS.New_String (To_String (Features));
                  Binding_Observe (int (Boolean'Pos (Valid)), int (Boolean'Pos (Refused)),
                                   C_Source, C_Features);
                  CS.Free (C_Source);
                  CS.Free (C_Features);
               end;
            end loop;
            Sawabona.Close (Cl);
         exception
            when E : others =>
               Check (False, "a client could be built (" & Exception_Message (E) & ")");
         end;
      end if;
      Fails := Fails + Natural (Binding_Finish);
   end Key_Binding;

   Where : aliased CS.chars_ptr;
   Raw   : CS.chars_ptr;

begin
   Put_Line ("sawabona-sdk-ada shared conformance vectors:");

   --  The vectors have to be THERE. A conformance test that passes because it
   --  could not find its input is the shape this replaces.
   Raw := Conformance_Vectors (Where'Access);
   if Raw = CS.Null_Ptr then
      Put_Line (Standard_Error,
                "the shared conformance vectors are not at " &
                (if Where = CS.Null_Ptr then "(unknown)" else CS.Value (Where)) &
                ". They live in the sawabona repository, checked out beside this one; set SAWABONA_VECTORS.");
      Ada.Command_Line.Set_Exit_Status (1);
      return;
   end if;

   if Cases_Load = 0 then
      Proof_Version_Reaches_The_Proof;
      Refusal_Code_Reaches_The_Public_Error;
      Cases_Unload;
   else
      --  The reason is already printed as a FAIL line by the mock.
      Fails := Fails + 1;
   end if;
   Key_Binding ("an_entitlement_for_another_key_is_refused",
                "/tmp/sawabona-ada-conformance-binding-refused");
   Key_Binding ("an_entitlement_for_our_own_key_is_accepted",
                "/tmp/sawabona-ada-conformance-binding-accepted");

   if Fails > 0 then
      Put_Line ("FAILED (" & Fails'Image & ")");
      Ada.Command_Line.Set_Exit_Status (1);
   else
      Put_Line ("all passed");
   end if;
end Test_Conformance;
