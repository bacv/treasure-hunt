# Review of the paid-claim path

Read-only review of `post.rs`, `pay.rs`, `session.rs`, `tools/pay.sh`, `tools/claim.py` and the judge in `chain/`, at
commit 4912f7c (`module/`, `chain/` and these scripts are the same at dc7df9f). Nothing was posted to a chain. The
payment tests use a stand-in for `blockchain_module`. No live run was made, so what the real chain and node do is read
from their source and not observed.

No way was found to win without the item's key, to forge a winning verdict, or to get a verdict before finality.

## State

Findings 1, 3, 4, 7 and 9 are fixed here, and 10 by 7a1260c on `master`. The others are open.

- `module/`, `tools/claim.py` and `tools/publish.sh` changed. `game/hunt.json` needs no new signature, but claims and
  verdicts have a new form: the old and new game and judge do not understand each other. Ship them together **with a new
  publish**, not during a running hunt, because claims already paid do not count under the new form.
- The payments file is now one per hunt. A payment still under way for an earlier hunt is no longer followed.

**Check on a chain before merging** (`pay.rs`, `post.rs` `message_id`). Both are read from node source 445493b only:

1. `get_channel_state` through `blockchain_module` returns `tip_message` as 64 hex characters, `tip_slot` as a number
   and `accredited_keys` as hex.
2. `message_id` (Blake2b-256 of the inscribe operation without its opcode byte) equals the node's `tip_message`.

Pass: a paid claim is reported final, and only one payment is made. If 1 fails, claims stay "sent". If only 2 fails, a
claim that is on the chain is reported "not sent" shortly after finality ("the money was used for something else"),
because its money is spent. Nothing is paid again by itself, but a player who claims again pays twice.

## Unrun, check before merging

State on 2026-12-25 with the fixes of a third review. The core tests (103, with 7
ignored), the Godot generation and solvability tests and the walk check pass on this machine. Not run:

- Anything on a chain with the fixes after a385685, including `tests/live_chain.rs`, which is ignored without a local
  chain. Test 270bda7 rather than d5e430b.
- A channel created with the keys `[theirs, ours]`: that the node then refuses our inscription, and the form in which
  `get_channel_state` gives `accredited_keys` through `blockchain_module`. The payer needs exactly `[our signer]` for a
  free channel, and takes any other form as a second key when it decides which block must be final.
- A channel reconfigured after it was taken, or while it holds our claim: that `tip_slot` moves and `tip_message` stays.
- A fork that removes a claim or moves it to another block. These cases ran with the stand-in chain only.
- The chain crate tests, on any machine with the real SDK (they die with SIGILL without ADX), and a full build of the
  chain crate. `cargo check` passed with an empty RocksDB archive, so linking is unproven. The new timeout test ran only
  with a stand-in SDK. `docs/claim-review/chain-review.rs` has never been compiled.
- The new "no record of paying" message in the running game. The game already shows other "not sent" messages.
- The last fix (270bda7) came after the third review and has only its test.

## Running the tests

Each test asserts the safe behaviour. Those of open findings are marked ignored and fail.

    cd module/rust-lib/core
    cargo test --offline --no-fail-fast
    cargo test --offline --no-fail-fast -- --ignored

On 2026-12-25 the normal run passed: 103 tests, and 7 ignored. Three of those are open findings, and
`tests/live_chain.rs` needs a local chain. A fix should remove the `ignore` line of its test.

## Findings, worst first

"Test" names a test in `module/rust-lib/core/tests/review_*.rs`. "Read" means found by reading only.

### 1. Fixed, was critical: a claim's channel could be taken from the mempool, and the player was then told it was final

`pay.rs` `on_chain` asks only whether the channel exists. The channel id is visible in the unmined transaction. Anyone
who inscribes to it first owns the channel, and the victim's transaction becomes invalid. The victim's game then says
"final", erases the transaction and will not claim the item again. The attacker can do this to the winning claim.

- Test: `a_claim_is_not_final_when_someone_else_took_its_channel_first`
- Read, in node source 445493b: a missing channel with a zero parent accepts any signer. The test assumes it.
- Fixed: a claim counts as on chain only while the channel's last message is its own inscription, and as final when
  that slot is final. A channel taken by another is paid for again, once that is final and our money is still unspent.
  If the new payment cannot be made, the claim goes back to "worked".
- Fixed: a channel made in front of ours with the keys `[theirs, ours]` counted as free, so the
  refused transaction was sent for ever and every later claim waited behind it. A channel without an inscription is now
  free only when our key is its only key. Tests: `tests/review_channel.rs`. The node lets only the key whose turn it
  is inscribe (`inscribe.rs`, `round_robin`). The first key has the first turn, and turns pass on only if the channel's
  config sets a `posting_timeframe` or `posting_timeout`. Read from source 445493b and not run.
- Left over: with `[theirs, ours]` and such a time set, our first transaction can become valid again when our turn comes.
  If the claim was paid again with other money by then, both can be mined, which costs a second fee.
- Fixed: an owner who reconfigured the channel moved `tip_slot` each time, so it was never
  final and the claim was never paid again. The payer now saves the chain slot where it first saw the channel taken and
  waits for that or for `tip_slot`, whichever is earlier. Left over: if a fork removes the take and it is mined again
  between two looks at the channel, or while the game is closed, the claim can be paid again before the take is final,
  and another fork could then cost a second fee.
- Still possible: taking the channel delays a claim by one finality each time, at one fee to the attacker, and it can be
  done to each new attempt. Claims queued behind it wait too. The delayed claim also ranks later, so with finding 2 a
  copier can get in front. Only commit, then reveal, closes this for the order of winners.
- Left over: a channel's owner who sets our key as its signer and clears its last message, after we have paid again,
  could still get the first transaction mined and cost us a second fee. It costs them fees too.
- Not run on a chain: that `get_channel_state` through `blockchain_module` gives `tip_message` and `tip_slot` as the
  node source does, and that our computed message id matches the node's. If either differs, claims stay "sent".

### 2. High: a player who worked every item can copy a claim and get in first

The claim carries the item's public key in clear. Working all 217 items takes about 40 minutes on one core. After that,
a bot reads pending claims, signs its own claim for the same item and gets it in first. `design.md` says a claim cannot
be copied: that holds only against players who have not done the work. It also lets a bot pay once per honest guess
instead of the 109 claims the design counts on.

- Tests: `a_rival_who_reads_the_mempool_cannot_get_in_front_with_the_same_item`,
  `f1_a_bot_that_worked_every_item_cannot_overtake_a_claim_it_saw_in_the_mempool`
- Not verified: how often a copy lands first on the real chain. With finding 1 the original can simply be dropped.
- Proposed, not built, for the user to decide: commit, then reveal (below).

### 3. Fixed, was high: claims, verdicts and payment records were not tied to one hunt

They name the world only. A reissue on the same building keeps the world name, the seed and therefore the item keys,
and `publish.sh` keeps the organiser key.

- An old claim is valid again, and anyone can inscribe it again: `a_claim_of_an_earlier_hunt_is_not_a_claim_of_this_hunt`,
  `f4_a_claim_made_for_an_earlier_hunt_in_the_same_building_is_not_a_claim_of_this_hunt`
- An old "not the treasure" verdict can be replayed, and it hides the later winning one from the game:
  `a_verdict_of_an_earlier_hunt_in_the_same_world_does_not_mark_the_item_empty`,
  `f5_a_verdict_of_an_earlier_hunt_cannot_be_replayed_to_hide_the_treasure_of_this_hunt`
- An item claimed in the last hunt cannot be claimed in the new one, and the game shows "claim sent" for ever:
  `a_new_hunt_in_the_same_world_can_claim_an_item_that_was_claimed_in_the_last_hunt`
- Read: `publish.sh` also reuses `.work/secret`, and the treasure is chosen from the secret and the world, so a second
  hunt on the same building has the same treasure item, which the first winner's verdict already showed.
- Fixed: `hunt.treasure` is in the claim's signature, the verdict and the name of the payments file, and `publish.sh`
  makes a new secret each time, keeping the old one and its answer if the publish fails.

### Found by the second review, fixed

A claim waiting for the change of an earlier payment was only in memory. After a restart it was back to "worked", with no
payment and no message. Waiting claims are now saved beside the payments file and paid after a restart. Test:
`tests/review_queue.rs`.

### Found by the third review, fixed

Each was proven by a test that failed before its fix, with a stand-in chain only. Nothing was run on a real chain. Tests:
`tests/review_second.rs`, and `tests/review_queue.rs` for the first.

- A claim ordered while an earlier one was being paid was saved as "sent" but not in the waiting list. Closing the game
  then dropped it without a message. Now the game says at its next start that it has no record of paying for the claim,
  and the player can claim again. It is not paid by itself: a claim sent by messaging, one handed back just before a
  crash and one whose payments file was removed look the same. In the last case, claiming again pays twice.
- A second key that reconfigured our channel in every finality moved `tip_slot`, so the claim was never final. Now,
  while the channel has other keys than only ours, the first slot counts in which the claim was seen, as long as the
  game keeps looking. It starts again from `tip_slot` after a restart, a failed look, 120 slots without a look, or a
  fork the game can see. So such a player must keep the game open for one finality. With only our key on the channel
  `tip_slot` counts as before. Left over: on a channel with a second key, a fork that moves the claim to a later block
  between two looks can look like a reconfiguration, and the claim is then called final too early by the slots between
  the two blocks.
- Money missed before the claim, or a taker of its channel, was seen on the chain still counted after a fork, so the
  claim was handed back too early and could be paid twice. Now the count starts again.
- A claim already paid could stay in the saved waiting list after a crash. Once handed back, it was paid by itself at the
  next start. Now the list is saved again without it when the game starts.

### Found by a review of those fixes

Stand-in chain only. Tests: `tests/review_third.rs`.

- Fixed: the fix for the second key read `accredited_keys` before it looked for our claim, so an answer without that
  list, or with it in another form than a list, left a claim that was on the chain "sent" for ever, and every later
  claim waited behind it. Before that fix such a claim became final. Now only a channel without our claim needs the
  list, and any other form counts as a second key, as written above.
- Fixed, and older than the third review: a second key on the channel could inscribe after our claim, and the game then
  said "not sent" although the claim was on the chain. Claiming again paid a second fee.
- Fixed: the first answer to that took our key on a used channel as proof that the claim landed, so a claim that never
  landed could be called final. Test: `tests/review_landed.rs`.

  When the money of a claim is gone and its channel does not show the claim, the game now reads the final blocks since
  the payment (`get_blocks`) and looks for the claim itself. Found means final, not found in all of them means not sent,
  and no answer means wait. Checked on a local chain with a rival who inscribes on top, and through the packaged module.
  The "never landed" case ran on the stand-in chain only.
- Fixed: the slot from which those blocks are read was not saved with the payment but at the next look, and then as the
  last 120 slots. A game closed right after paying, or with a payments file from before that fix, missed a claim mined
  earlier, said "not sent", and claiming again paid a second fee. Now the slot is saved with the payment. A record
  without it is searched from slot 0, up to 3,000 slots a look, which takes long on an old chain, and later claims wait.
  Stand-in chain only. Test: `tests/review_start.rs`.

### 4. Fixed, was high: claims that took no work delayed the winner's verdict

Any Ed25519 key passes as an item key, and verdicts were sent one at a time in board order. With N junk claims ahead,
the winner waited for N verdicts. The cost to the attacker is only the fee of each.

- Test: `f2_claims_that_took_no_work_cannot_hold_back_the_verdict_of_the_winner`
- Fixed: `relay.rs` sends new winning verdicts first, then repeats of winning ones, then new other verdicts, then
  repeats of those. Winning and other repeats each have their own pause of 2 s, so asking again and again for a
  winning verdict does not hold back repeats of others. While new other verdicts wait, a repeat of a winning one goes
  ahead of them at most once in five sends, so such asking slows them by at most a quarter. The state file is unchanged: it counts the
  verdicts sent without a gap, so after a restart a winning verdict sent ahead of that count is sent once more.
- Still possible, once the winning claim is final and read:
  - The one send in flight goes first: up to 30 s if `logosctl` hangs, and 5 s more if it fails.
  - New verdicts of earlier winners go first, one send each. Their number has no limit, but each needs the worked result
    of the treasure item and a fee. With `interim`, the organiser pays the fee for claims that arrive by messaging,
    outside the post budget, up to `limits.finders` (1,024).
  - A lost winning verdict is repeated after all new winning ones, later winners too, and after the winning repeats
    already waiting, one every 2 s at most. Anyone can ask for those, but only one per winner waits at a time, so
    with 1,024 winners it can wait 34 minutes, and longer while new verdicts wait.
  - The judge handles messages in the order they arrive, so up to 1,024 waiting claim messages, junk too, are checked
    before it sees that a send has ended.
- Still possible, before that: every inscription up to the last final block is read and checked before any verdict is
  sent, without a limit on their number. A restart reads again from `from_slot`. Junk on the chain makes this longer,
  by a check for each and not by a send. With `interim`, a winning claim from messaging also waits for the posts not yet
  mined (one by default).
- Junk still delays the verdicts of honest wrong claims, one send each. Their repeats also wait behind repeats of
  junk, which anyone can ask for without a fee: 2 s for each junk entry, as before this change.
- Not built, for the user to decide: the organiser works all 217 items once (about 40 minutes) and the judge drops
  claims with other keys. This removes the free junk, but not junk from someone who worked the items.

### 5. Medium: a short fork or a slow wallet makes the game forget a claim that can still be mined, then pay again

Fixed: a claim is now handed back only when its money has been missing for 12 steps and a block
later than the first miss is final. So "not sent" comes about one finality later than before, and claims queued behind it
wait as long. Still possible: a wallet that leaves the money out of its list for longer than that.

After 12 steps without the input note, `pay.rs` deletes the record. The player claims again, and both transactions can
be mined. The steps are not time: every queued claim adds one, so 36 s can shrink to nothing.

- Tests: `a_short_fork_does_not_make_the_next_claim_forgotten_and_paid_twice`,
  `a_claim_that_can_still_be_mined_is_not_forgotten_and_paid_twice`
- Not verified: that a transaction with a missing input stays in the real mempool.
- Fix: keep the record until its inputs are spent by another transaction in a final block.

### 6. Medium: two saves at once can leave a broken progress file, which is then read as empty

Fixed: saves of one session take turns, so an older state cannot overwrite a newer one either. Still
open: a file that does not parse is read as empty progress without a message.

All threads write the same temporary file without a lock. A file that does not parse becomes empty progress without a
message. No money is lost.

- Test: `saves_from_two_threads_never_leave_a_broken_progress_file`
- Fix: lock around the save, use a unique temporary name, and keep a file that does not parse.

### 7. Fixed, was medium: the judge and `glassworks-chain read` could name different winners

The judge rejected a padded claim and `read` accepted it, so the public check could contradict the signed verdict.

- Test: `f6_the_judge_and_the_public_read_command_name_the_same_winner`
- Fixed: the check for the exact bytes is in `Hunt::judge`, which both use.

### 8. Medium: blocks the node leaves out are never judged (read)

`finalized` in `chain/src/main.rs` does not check parent links or that the range ends at the last final block, and the
next slot only moves forward.

### 9. Fixed, was medium: a node that stopped answering hung the judge

The HTTP client has no timeout, and the chain read was awaited inside the only loop, so verdicts, saving and SIGTERM
waited.

- Test: `a_node_that_stops_answering_does_not_hang_the_read_of_the_chain` in `chain/src/main.rs`
- Fixed: each request for the chain read, and the funding of a post, fails after 30 s and is tried again. The read runs
  beside the loop, at most 1,000 slots at a time, so verdicts, messages, saving and SIGTERM go on.
- With `interim`, no post is made and the channel is not followed while a read runs, as before. While the node does not
  answer a funding request, the loop still waits for it, up to 30 s each time, but SIGTERM stops the judge at once.
- Run only with a stand-in for the Logos SDK and the node: there, the old judge did not stop on SIGTERM and sent 7 of 16
  verdicts, and the new one stopped at once, sent all 16 and went on when the node answered again. **Never run with the
  real SDK**, with which it only passed `cargo check`.

The chain crate's test program dies with SIGILL on this CPU, which has no ADX, so the test above and the one for 8 in
`docs/claim-review/chain-review.rs` need a machine with ADX. For 9, run `cargo test` in `chain/`. For 8, which **has
never run**, copy the file to `chain/src/review.rs`, add `#[cfg(test)] mod review;` to `main.rs`, and run
`cargo test review`. The stand-in's answers may need correcting first.

### 10. Fixed in 7a1260c, was medium: a player who pays could not ask again for a lost verdict (read)

`resend` in `session.rs` returns early when there is a payer, so the judge's repeat path is never used, and the judge's
own retry is kept in memory only.

### 11. Medium: with `interim` on, claims are free (read)

Claims from messaging are judged at no cost to the player, up to 256 per player for 217 items. Do not use `interim` in
a hunt with a prize.

### 12. Medium: the payments file is not synced before the payment is sent

Fixed: a file cut short by a crash stopped the game at every start. Files are now flushed to the disk before they replace
the old one. If the payments file is damaged anyway, the game sets it aside, goes on with the copy from before the last
change, and pays none of the waiting claims by itself. The player is told which claims have no payment record.

- Test: `a_payments_file_cut_short_by_a_crash_does_not_stop_the_hunt_for_good` (shows the failed start; the missing
  sync is read)
- Fix: sync the file and its folder before the rename, and keep the previous file.

### Low

- "Final" compares the last final slot with the slot where the game first saw the claim, not the claim's block:
  `final_is_only_said_when_the_block_with_the_claim_is_final`
- `Post::sign` checks neither inputs nor fee, though `design.md` says it does. `pay.rs` does check, but
  `glassworks-cli sign` and `tools/claim.py` do not: `signing_refuses_a_fee_that_takes_the_whole_note`
- Fixed for winners: a saved `told` count ahead of the chain silenced verdicts:
  `f3_a_restart_of_the_judge_whose_saved_count_is_ahead_of_the_chain_still_announces_the_winner`. It needs a judge
  without `interim` (which never lowers the count) whose chain holds over 1,024 claims fewer than the count: a local
  chain that was reset while `hunt.json` and the state folder were kept, a later `from_slot`, or a state folder from
  another chain. Every entry more than 1,024 below the count then got no verdict unless someone asked again, so other
  players did not learn of the winner. Now every winner below the count is queued as a repeat after a restart. Still so:
  wrong claims that far below the count, and claims between the chain's end and the count, are only answered when asked
  again.
- Fixed: a signature in upper case passed, so a claim had two spellings: `f7_a_claim_has_exactly_one_spelling`. Now
  `wire.rs` refuses upper case in every signature, as it did in keys.
- Fixed with 9: a failed chain read started again from `from_slot`. Now it goes on from the last 1,000 slots it read.

## Commit, then reveal (finding 2)

1. The player inscribes `commit = hash(hunt, player, claim, nonce)`, signed by the player. The nonce is random, or a bot
   could try all 217 keys against the hash.
2. When that is final, the game inscribes the claim and the nonce.
3. The judge orders winners by the place of the commitment, and accepts a reveal only within a fixed number of slots
   after it.

A copier who sees a reveal is too late, because their commitment comes after. A bot could still commit to all 217 items
in advance and reveal only the one it sees revealed. The time limit makes it pay 217 commitments in every window.

| | Today | Commit, then reveal |
|---|---|---|
| Fees per claim | 1 | 2 (one claim cost 1,708 units on the local chain) |
| Time to a verdict | one finality | two finalities, plus the reveal window |

Finality is about 10 minutes at 30 blocks of 20 s (`logos.md`), so a verdict takes about 20 minutes plus the window,
for example 30 to 60 minutes in total. The game must run, or be started again, to reveal in time; a missed window loses
the first fee. The judge cannot name a winner until every earlier window has closed.

## Checked and found safe

- A copied proof fails under another player; weak keys are rejected.
- A winning verdict needs the organiser's signature and a salt and key that fit the commitment.
- The game signs only its own claim, with change to its own wallet, at most 10,000 in fee.
- A crash between saving and sending sends the same transaction again, not a second one.
- Nothing from the network can order a claim, and the agent's tools cannot claim.
- With a payer, claims never go over messaging.
- No salt or answer is in logs, state files or git; the salt appears only in a winning verdict after finality.
- Hostile inscriptions: large ones are dropped before parsing, and no way to crash the judge was found.
