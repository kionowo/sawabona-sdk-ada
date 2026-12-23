--  Consumer-link smoke test.
--
--  A minimal application that `with`s ONLY the production Sawabona package and
--  links against the SDK + the production C library WITHOUT test/abi_probe.o.
--  If the production package still imported a test-only sawabona_abi_* symbol,
--  this link would fail with an undefined reference — which is exactly the
--  regression this target guards against. It also constructs a client and calls
--  a trivial entry to prove the linked SDK is usable, not merely link-clean.
with Ada.Text_IO;           use Ada.Text_IO;
with Ada.Command_Line;
with Ada.Strings.Unbounded;  use Ada.Strings.Unbounded;
with Sawabona;

procedure Consumer_Smoke is
   C   : Sawabona.Client;
   Cfg : Sawabona.Config;
begin
   Cfg.Server_URL   := To_Unbounded_String ("http://localhost:9/");
   Cfg.License_Key  := To_Unbounded_String ("TEST-LICENSE-KEY");
   Cfg.Allow_Insecure_Http := True;  --  a loopback test engine
   Cfg.Allow_Unsigned_Fallback := True;  --  and no trust anchor for it
   Cfg.Product_Slug := To_Unbounded_String ("demo");
   Cfg.Cache_Dir    := To_Unbounded_String ("/tmp/sawabona-ada-smoke-cache");

   Sawabona.Create (C, Cfg);
   --  Trivial offline-safe call: no cache => quota denied. We only need the
   --  linked SDK to run, not to reach a server.
   if not Sawabona.Check_Quota (C, "api_call", 1) then
      Put_Line ("consumer-link smoke: client constructed, offline quota denied (expected)");
   end if;
   Sawabona.Close (C);

   Put_Line ("consumer-link smoke: OK (linked + ran WITHOUT test/abi_probe.o)");
exception
   when Sawabona.Sawabona_Error =>
      Put_Line ("consumer-link smoke: FAIL (Sawabona_Error during construction)");
      Ada.Command_Line.Set_Exit_Status (1);
end Consumer_Smoke;
