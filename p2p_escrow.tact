// BYTCOIN P2P Escrow v3.3 FINAL - NO HOLES
// ALUR:
// KIND 0 (Kripto): Fund (seller kirim aset) -> Buyer bayar off-chain -> Paid (buyer) -> Release (seller cek bayar) -> Cair ke buyer
// KIND 1 (Barang/Jasa, Jaminan): Fund (seller kirim jaminan) -> Buyer bayar off-chain -> Paid (buyer) -> Kirim barang -> Release (buyer klik Selesai) -> Jaminan balik ke seller
// PRINSIP:
// 1. SEBELUM Paid: dana milik funder. Timeout -> balik ke funder.
// 2. SETELAH Paid: dana jadi dana SENGKETA. TIDAK ADA timeout yang balikin otomatis ke siapa pun.
// 3. Object hanya 1x, hanya oleh pihak yang dirugikan. Proposal ke-2 FINAL.
// 4. Arbiter ngilang -> diganti, dana tidak ikut hangus.
// 5. RequestCancel bisa ditolak. Tidak ada state yang bisa ngunci selamanya.

import "@stdlib/deploy";

message(0x50320001) Fund { id: Int as uint64; buyer: Address; amount: Int as coins; kind: Int as uint8; ttl: Int as uint32; }
message(0x50320002) Paid { id: Int as uint64; }
message(0x50320003) Release { id: Int as uint64; }
message(0x50320004) Cancel { id: Int as uint64; }
message(0x50320005) Dispute { id: Int as uint64; }
message(0x50320006) ProposeResolve { id: Int as uint64; toBuyer: Bool; }
message(0x50320007) ObjectResolve { id: Int as uint64; }
message(0x50320008) ExecuteResolve { id: Int as uint64; }
message(0x50320009) ExpireRefund { id: Int as uint64; }
message(0x5032000A) ExpireToDispute { id: Int as uint64; }
message(0x5032000C) SetArbiter { arbiter: Address; }
message(0x5032000D) WithdrawDust { }
message(0x5032000E) RequestCancel { id: Int as uint64; }
message(0x5032000F) ConfirmCancel { id: Int as uint64; }
message(0x50320010) ReplaceArbiter { id: Int as uint64; newArbiter: Address; }
message(0x50320011) RejectCancel { id: Int as uint64; }
message(0x50320012) ExpireCancelRequest { id: Int as uint64; }

struct Deal {
    seller: Address;
    buyer: Address;
    arbiter: Address;
    amount: Int as coins;
    kind: Int as uint8;
    state: Int as uint8; // 0=Funded, 1=Paid, 2=Dispute, 3=Proposal, 4=CancelRequested
    expires: Int as uint32;
    disputeExpires: Int as uint32;
    cancelExpires: Int as uint32;
    proposalToBuyer: Int as int8; // -1=tidak ada, 0=ke seller, 1=ke buyer
    proposalAt: Int as uint32;
    proposalCount: Int as uint8;
    objectUsed: Int as uint8;
}

contract P2PEscrow with Deployable {
    owner: Address;
    arbiter: Address;
    deals: map<Int as uint64, Deal>;
    total: Int as uint64;
    active: Int as uint64;
    locked: Int as coins;

    init(owner: Address) {
        self.owner = owner;
        self.arbiter = owner;
        self.deals = emptyMap();
        self.total = 0;
        self.active = 0;
        self.locked = 0;
    }

        receive(msg: Fund) {
        let ctx: Context = context();
        require(msg.amount >= ton("0.1"), "Amount too small");
        require(ctx.value >= msg.amount + ton("0.05"), "Send amount + 0.05 GRAM reserve");
        require(msg.kind <= 1, "Invalid kind");
        require(msg.ttl >= 900 && msg.ttl <= 2592000, "Invalid time limit");
        require(msg.buyer != ctx.sender, "Buyer must differ from seller");
        require(ctx.sender != self.arbiter, "Seller cannot be arbiter");
        require(msg.buyer != self.arbiter, "Buyer cannot be arbiter");
        require(self.deals.get(msg.id) == null, "Order already funded");
        self.deals.set(msg.id, Deal{
            seller: ctx.sender, buyer: msg.buyer, arbiter: self.arbiter,
            amount: msg.amount, kind: msg.kind, state: 0,
            expires: now() + msg.ttl, disputeExpires: 0, cancelExpires: 0,
            proposalToBuyer: -1, proposalAt: 0, proposalCount: 0, objectUsed: 0
        });
        self.total = self.total + 1;
        self.active = self.active + 1;
        self.locked = self.locked + msg.amount;
        let excess: Int = ctx.value - msg.amount - ton("0.05");
        if (excess > 0) {
            send(SendParameters{ to: ctx.sender, value: excess, bounce: false, mode: SendPayGasSeparately });
        }
    }

    receive(msg: Paid) {
        let d: Deal = self.mustGet(msg.id);
        require(sender() == d.buyer, "Only the buyer");
        require(d.state == 0, "Already paid/disputed");
        require(now() <= d.expires, "Order expired, use ExpireRefund");
        self.update(msg.id, d, 1, d.disputeExpires, 0, -1, 0, d.proposalCount, d.objectUsed);
    }

    receive(msg: Release) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 1, "Need Paid first");
        require(now() <= d.expires, "Expired, use ExpireToDispute");
        if (d.kind == 0) {
            require(sender() == d.seller, "Only seller can release asset");
            self.payout(msg.id, d.buyer, d.amount);
        } else {
            require(sender() == d.buyer, "Only buyer can confirm receipt");
            self.payout(msg.id, d.seller, d.amount);
        }
    }

    receive(msg: Cancel) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 0, "Already paid, cannot cancel unilaterally");
        require(sender() == d.seller, "Only seller can cancel own fund");
        self.payout(msg.id, d.seller, d.amount);
    }

    // === CANCEL FLOW - TIDAK BISA NGUNCI ===
    receive(msg: RequestCancel) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 1, "Can only request cancel after Paid");
        require(sender() == d.seller, "Only seller can request cancel");
        // RequestCancel kadaluarsa 24 jam, setelah itu bisa di-expire balik ke Paid
        self.update(msg.id, d, 4, d.disputeExpires, now() + 86400, -1, 0, d.proposalCount, d.objectUsed);
    }

    receive(msg: ConfirmCancel) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 4, "No cancel request");
        require(sender() == d.buyer, "Only buyer can confirm cancel");
        self.payout(msg.id, d.seller, d.amount);
    }

    receive(msg: RejectCancel) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 4, "No cancel request");
        require(sender() == d.buyer, "Only buyer can reject cancel");
        self.update(msg.id, d, 1, d.disputeExpires, 0, -1, 0, d.proposalCount, d.objectUsed);
    }

    receive(msg: ExpireCancelRequest) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 4, "No cancel request");
        require(now() > d.cancelExpires, "Cancel request not expired yet");
        // Siapa pun boleh balikin ke Paid, biar ga kejebak di state 4 selamanya
        self.update(msg.id, d, 1, d.disputeExpires, 0, -1, 0, d.proposalCount, d.objectUsed);
    }

    // SEBELUM Paid: balik ke funder. ADIL.
    receive(msg: ExpireRefund) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 0, "Not in funded state");
        require(now() > d.expires, "Not expired yet");
        self.payout(msg.id, d.seller, d.amount);
    }

    receive(msg: ExpireToDispute) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 1 || d.state == 4, "Not in paid state");
        require(now() > d.expires, "Not expired yet");
        self.update(msg.id, d, 2, now() + 604800, 0, -1, 0, d.proposalCount, d.objectUsed);
    }

    receive(msg: Dispute) {
        let d: Deal = self.mustGet(msg.id);
        require(sender() == d.seller || sender() == d.buyer, "Only parties");
        require(d.state == 1 || d.state == 4, "Can only dispute after paid");
        self.update(msg.id, d, 2, now() + 604800, 0, -1, 0, d.proposalCount, d.objectUsed);
    }

        receive(msg: ProposeResolve) {
        let d: Deal = self.mustGet(msg.id);
        require(sender() == d.arbiter, "Only snapshot arbiter for this order");
        require(d.state == 2, "No dispute opened");
        require(now() <= d.disputeExpires, "Dispute expired, replace arbiter first");
        require(d.proposalCount < 2, "Already final proposal");
        let newCount: Int = d.proposalCount + 1;
        let toBuyer: Int = 0;
        if (msg.toBuyer) { toBuyer = 1; }
        let newDisputeExpires: Int = d.disputeExpires;
        let need: Int = now() + 172800 + 86400;
        if (need > newDisputeExpires) { newDisputeExpires = need; }
        self.update(msg.id, d, 3, newDisputeExpires, 0, toBuyer, now(), newCount, d.objectUsed);
    }

    // OBJECT: hanya 1x, hanya oleh pihak yang DIRUGIKAN
    receive(msg: ObjectResolve) {
        let d: Deal = self.mustGet(msg.id);
        require(sender() == d.seller || sender() == d.buyer, "Only parties");
        require(d.state == 3, "No proposal to object");
        require(d.proposalCount == 1, "Final proposal cannot be objected - wait 48h for Execute");
        require(d.objectUsed == 0, "Object already used once");
        // Kalo proposal ke buyer, yang boleh protes cuma seller. Kalo ke seller, cuma buyer.
        if (d.proposalToBuyer == 1) {
            require(sender() == d.seller, "Beneficiary cannot object own proposal");
        } else {
            require(sender() == d.buyer, "Beneficiary cannot object own proposal");
        }
        let newDisputeExpires: Int = d.disputeExpires;
        let need: Int = now() + 172800;
        if (need > newDisputeExpires) { newDisputeExpires = need; }
        self.update(msg.id, d, 2, newDisputeExpires, 0, -1, 0, d.proposalCount, 1);
    }

    receive(msg: ExecuteResolve) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 3, "No proposal");
        require(now() >= d.proposalAt + 172800, "Wait 48h objection period");
        if (d.proposalToBuyer == 1) {
            self.payout(msg.id, d.buyer, d.amount);
        } else {
            self.payout(msg.id, d.seller, d.amount);
        }
    }

    // REPLACE ARBITER: hanya saat state 2 (tidak ada proposal jalan).
    // Kalo sudah proposal, jangan diganggu, tunggu Execute.
    // Kalo owner ngilang 7 hari setelah disputeExpires, siapa pun boleh fallback ke owner.
        receive(msg: ReplaceArbiter) {
        let d: Deal = self.mustGet(msg.id);
        require(d.state == 2, "Cannot replace arbiter while proposal running");
        require(now() > d.disputeExpires, "Dispute not expired yet");
        require(msg.newArbiter != d.seller, "New arbiter cannot be seller");
        require(msg.newArbiter != d.buyer, "New arbiter cannot be buyer");
        if (now() <= d.disputeExpires + 604800) {
            require(sender() == self.owner, "Only owner can replace arbiter in first 7 days");
        } else {
            require(msg.newArbiter == self.owner, "Fallback must be to owner");
        }
        self.deals.set(msg.id, Deal{
            seller: d.seller, buyer: d.buyer, arbiter: msg.newArbiter,
            amount: d.amount, kind: d.kind, state: 2,
            expires: d.expires, disputeExpires: now() + 604800, cancelExpires: 0,
            proposalToBuyer: -1, proposalAt: 0, proposalCount: d.proposalCount, objectUsed: d.objectUsed
        });
    }

    receive(msg: SetArbiter) {
        require(sender() == self.owner, "Only owner");
        self.arbiter = msg.arbiter;
    }

    receive(msg: WithdrawDust) {
        require(sender() == self.owner, "Only owner");
        let reserve: Int = ton("0.1") + ton("0.05") * self.active;
        let dust: Int = myBalance() - self.locked - reserve;
        require(dust > 0, "No dust to withdraw");
        send(SendParameters{ to: self.owner, value: dust, bounce: false, mode: SendPayGasSeparately });
    }

    fun mustGet(id: Int): Deal {
        let d: Deal? = self.deals.get(id);
        require(d != null, "Order not found");
        return d!!;
    }

    fun update(id: Int, old: Deal, state: Int, disputeExpires: Int, cancelExpires: Int, proposalToBuyer: Int, proposalAt: Int, proposalCount: Int, objectUsed: Int) {
        self.deals.set(id, Deal{
            seller: old.seller, buyer: old.buyer, arbiter: old.arbiter,
            amount: old.amount, kind: old.kind, state: state,
            expires: old.expires, disputeExpires: disputeExpires, cancelExpires: cancelExpires,
            proposalToBuyer: proposalToBuyer, proposalAt: proposalAt,
            proposalCount: proposalCount, objectUsed: objectUsed
        });
    }

    fun payout(id: Int, to: Address, amount: Int) {
        self.deals.set(id, null);
        self.active = self.active - 1;
        self.locked = self.locked - amount;
        send(SendParameters{ to: to, value: amount, bounce: false, mode: SendPayGasSeparately });
    }

    get fun deal(id: Int): Deal? { return self.deals.get(id); }
    get fun arbiter(): Address { return self.arbiter; }
    get fun total(): Int { return self.total; }
    get fun active(): Int { return self.active; }
    get fun locked(): Int { return self.locked; }
    get fun balance(): Int { return myBalance(); }
}