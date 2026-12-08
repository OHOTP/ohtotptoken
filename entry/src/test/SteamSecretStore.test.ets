import { describe, expect, it } from '@ohos/hypium';
import { SteamAuth, SteamSecretStore } from 'common';
import { MemoryNamedSecretStore } from './fakes/BackupFakes';

const prefix = 'opt_steam_sec_fixture_';

function authWithSecrets(refresh: string): SteamAuth {
  const auth = new SteamAuth();
  auth.identitySecret = 'fixture-identity';
  auth.revocationCode = 'fixture-revocation';
  auth.secret1 = 'fixture-secret-1';
  auth.sessionId = 'fixture-session';
  auth.refreshToken = refresh;
  auth.accessToken = 'temporary-access';
  return auth;
}

export default function steamSecretStoreTest() {
  describe('steamSecretStoreTest', () => {
    it('stages_and_loads_complete_bundle_without_access_token', 0, async () => {
      const backend = new MemoryNamedSecretStore();
      const store = SteamSecretStore.getInstance();
      store.useBackendForTest(backend);
      const original = authWithSecrets('a'.repeat(2000));
      const first = await store.stage('fixture', original, -1);
      expect(first).assertEqual(1);
      expect(backend.secrets.has(prefix + 'bundle_1_1')).assertTrue();

      const restored = new SteamAuth();
      restored.assetSlot = first;
      await store.load('fixture', restored);
      expect(restored.hasSameStoredSecrets(original)).assertTrue();
      expect(restored.accessToken).assertEqual('');

      const next = await store.stage('fixture', authWithSecrets('replacement'), first);
      expect(next).assertEqual(2);
      await store.discard('fixture', first);
      restored.assetSlot = next;
      await store.load('fixture', restored);
      expect(restored.refreshToken).assertEqual('replacement');
      await store.remove('fixture');
      expect(backend.secrets.size).assertEqual(0);
    });

    it('partial_asset_write_is_rejected_and_preserves_previous_slot', 0, async () => {
      const backend = new MemoryNamedSecretStore();
      const store = SteamSecretStore.getInstance();
      store.useBackendForTest(backend);
      const first = await store.stage('fixture', authWithSecrets('committed'), -1);
      backend.failUpsertFor.add(prefix + 'bundle_2_1');
      let failed = false;
      try {
        await store.stage('fixture', authWithSecrets('b'.repeat(2000)), first);
      } catch (_) {
        failed = true;
      }
      expect(failed).assertTrue();
      expect(backend.secrets.has(prefix + 'bundle_2_0')).assertFalse();
      const original = new SteamAuth();
      original.assetSlot = first;
      await store.load('fixture', original);
      expect(original.refreshToken).assertEqual('committed');
    });

    it('honors_empty_reference_and_rejects_incomplete_or_corrupt_bundle', 0, async () => {
      const backend = new MemoryNamedSecretStore();
      const store = SteamSecretStore.getInstance();
      store.useBackendForTest(backend);
      const empty = new SteamAuth();
      empty.assetSlot = await store.stage('fixture', empty, -1);
      expect(empty.assetSlot).assertEqual(-1);
      backend.secrets.set(prefix + 'rev', 'legacy-revocation');
      await store.load('fixture', empty);
      expect(empty.revocationCode).assertEqual('');

      empty.assetSlot = 1;
      await store.load('fixture', empty);
      backend.secrets.set(prefix + 'bundle_1', '2');
      backend.secrets.set(prefix + 'bundle_1_0', '{"refreshToken":"incomplete"}');
      await store.load('fixture', empty);
      expect(empty.refreshToken).assertEqual('');
      backend.secrets.set(prefix + 'bundle_1', '1');
      await store.load('fixture', empty);
      expect(empty.refreshToken).assertEqual('');
      backend.secrets.set(prefix + 'bundle_1_0', 'broken JSON');
      await store.load('fixture', empty);
      expect(empty.refreshToken).assertEqual('');
    });

    it('reads_legacy_aliases_and_does_not_discard_existing_values_when_absent', 0, async () => {
      const backend = new MemoryNamedSecretStore();
      const store = SteamSecretStore.getInstance();
      store.useBackendForTest(backend);
      const auth = authWithSecrets('legacy-in-memory');
      await store.load('fixture', auth);
      expect(auth.refreshToken).assertEqual('legacy-in-memory');
      backend.secrets.set(prefix + 'id', 'old-identity');
      backend.secrets.set(prefix + 'rev', 'old-revocation');
      backend.secrets.set(prefix + 'rt_0', 'old-');
      backend.secrets.set(prefix + 'rt_1', 'refresh');
      await store.load('fixture', auth);
      expect(auth.identitySecret).assertEqual('old-identity');
      expect(auth.revocationCode).assertEqual('old-revocation');
      expect(auth.refreshToken).assertEqual('old-refresh');
    });
  });
}
