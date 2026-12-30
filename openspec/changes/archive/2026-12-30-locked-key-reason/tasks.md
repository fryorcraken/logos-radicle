# Tasks

- [x] 1.1 Test `canWriteLocal` in Embedded with a plaintext key and with an
  encrypted one, in two homes, and that both identity reads agree on `nodeId`.
- [x] 1.2 Test the locked-key wording in both modes over one home. Seen failing
  before 2.1.
- [x] 2.1 Carry `lockedKeyReason` from `storeForSettings` to the signer.
- [x] 2.2 Test in Rust that the probe and both writes give the caller's
  sentence, or the default when there is none.
