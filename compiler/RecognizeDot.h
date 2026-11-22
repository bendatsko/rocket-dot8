#ifndef ROCKET_DOT8_RECOGNIZE_DOT_H
#define ROCKET_DOT8_RECOGNIZE_DOT_H

#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/SmallPtrSet.h"
#include "llvm/Analysis/LoopInfo.h"
#include "llvm/Config/llvm-config.h"
#include "llvm/IR/IRBuilder.h"
#include "llvm/IR/Module.h"
#include "llvm/Transforms/Utils/BasicBlockUtils.h"
#include "llvm/Transforms/Utils/Cloning.h"
#include "llvm/Transforms/Utils/Local.h"
namespace {
using namespace llvm;

#if LLVM_VERSION_MAJOR >= 23
using ConditionalBranch = CondBrInst;
using UnconditionalBranch = UncondBrInst;
#else
using ConditionalBranch = BranchInst;
using UnconditionalBranch = BranchInst;
#endif

struct Address {
  Value *Base = nullptr;
  Value *Offset = nullptr;
  GetElementPtrInst *Element = nullptr;
};

// Match a pretested signed-i32 range and a single signed byte-product
// reduction. The loop body must contain only instructions used by that
// pattern. Outer loops and code following the dot keep their original CFG.
class DotLoop {
public:
  explicit DotLoop(Loop &L) : L(L) {}

  bool match() {
    Header = L.getHeader();
    Body = L.getLoopLatch();
    Entry = L.getLoopPreheader();
    Exit = L.getUniqueExitBlock();
    if (L.getNumBlocks() != 2 || !Body || Header == Body || !Entry || !Exit ||
        Header->hasAddressTaken() || Body->hasAddressTaken() ||
        Exit->getSinglePredecessor() != Header)
      return false;

    auto *Branch = dyn_cast<ConditionalBranch>(Header->getTerminator());
    Instruction *Backedge = Body->getTerminator();
    if (!Branch || Branch->getNumSuccessors() != 2 ||
        !isa<UnconditionalBranch>(Entry->getTerminator()) ||
        !isa<UnconditionalBranch>(Backedge) ||
        Backedge->getNumSuccessors() != 1 ||
        Backedge->getSuccessor(0) != Header)
      return false;
    auto *Test = dyn_cast<ICmpInst>(Branch->getCondition());
    if (!Test || Test->getParent() != Header)
      return false;

    auto Pred = Test->getPredicate();
    if (Branch->getSuccessor(0) == Exit && Branch->getSuccessor(1) == Body)
      Pred = ICmpInst::getInversePredicate(Pred);
    else if (Branch->getSuccessor(0) != Body || Branch->getSuccessor(1) != Exit)
      return false;

    if (Pred == ICmpInst::ICMP_SLT) {
      Index = dyn_cast<PHINode>(Test->getOperand(0));
      Length = Test->getOperand(1);
    } else if (Pred == ICmpInst::ICMP_SGT) {
      Index = dyn_cast<PHINode>(Test->getOperand(1));
      Length = Test->getOperand(0);
    }
    if (!Index || Index->getParent() != Header ||
        !Index->getType()->isIntegerTy(32) || !L.isLoopInvariant(Length) ||
        !hasTwoInputs(Index) ||
        !isInt(Index->getIncomingValueForBlock(Entry), 0))
      return false;

    Inc = dyn_cast<BinaryOperator>(Index->getIncomingValueForBlock(Body));
    if (!Inc || Inc->getParent() != Body ||
        Inc->getOpcode() != Instruction::Add ||
        !isInt(otherOperand(Inc, Index), 1))
      return false;

    for (PHINode &P : Header->phis()) {
      if (&P == Index)
        continue;
      if (Sum || !P.getType()->isIntegerTy(32) || !hasTwoInputs(&P))
        return false;
      Sum = &P;
    }
    if (!Sum)
      return false;
    Initial = Sum->getIncomingValueForBlock(Entry);
    Add = dyn_cast<BinaryOperator>(Sum->getIncomingValueForBlock(Body));
    if (!Add || Add->getParent() != Body ||
        Add->getOpcode() != Instruction::Add)
      return false;
    auto *Mul = dyn_cast_or_null<BinaryOperator>(otherOperand(Add, Sum));
    if (!Mul || Mul->getParent() != Body ||
        Mul->getOpcode() != Instruction::Mul ||
        !matchOperand(Mul->getOperand(0), Left) ||
        !matchOperand(Mul->getOperand(1), Right))
      return false;

    for (Instruction *I : std::initializer_list<Instruction *>{
             Index, Sum, Test, Branch, Inc, Add, Mul, Backedge})
      Matched.insert(I);

    bool ReturnsSum = false;
    for (PHINode &P : Exit->phis())
      ReturnsSum |= P.getIncomingValueForBlock(Header) == Sum;
    if (!ReturnsSum)
      return false;

    for (BasicBlock *B : {Header, Body}) {
      for (Instruction &I : *B) {
        if (!Matched.contains(&I))
          return false;
        for (User *U : I.users()) {
          auto *Use = dyn_cast<Instruction>(U);
          if (!Use ||
              (!L.contains(Use) &&
               (&I != Sum || Use->getParent() != Exit || !isa<PHINode>(Use))))
            return false;
        }
      }
    }
    return true;
  }

  void replace(Function &Helper) {
    Function *F = Header->getParent();
    BasicBlock *CallBlock =
        BasicBlock::Create(F->getContext(), "dot8.call", F, Header);
    IRBuilder<> B(CallBlock);
    Value *A = lowerAddress(Left, B);
    Value *C = lowerAddress(Right, B);
    // The C helper has a defined-value argument. Freeze a potentially
    // poison initial sum so a poison result can be refined without
    // introducing immediate undefined behavior at the ABI boundary.
    Value *InitialBits = B.CreateFreeze(Initial);
    CallInst *Call =
        B.CreateCall(&Helper, {A, C, Length, InitialBits}, "dot8.sum");
    Call->addRetAttr(Attribute::SExt);
    Call->addParamAttr(2, Attribute::SExt);
    Call->addParamAttr(3, Attribute::SExt);
    B.CreateBr(Exit);

    // The original pretest also protects address expressions from evaluation
    // on zero-trip inputs, including null arguments for an empty dot.
    B.SetInsertPoint(Entry->getTerminator());
    B.CreateCondBr(B.CreateICmpSGT(Length, B.getInt32(0)), CallBlock, Exit);
    Entry->getTerminator()->eraseFromParent();

    for (PHINode &P : Exit->phis()) {
      Value *V = P.getIncomingValueForBlock(Header);
      P.addIncoming(V == Sum ? Initial : V, Entry);
      P.addIncoming(V == Sum ? Call : V, CallBlock);
    }
    DeleteDeadBlocks({Header, Body});
  }

private:
  friend class FusedReduction;

  static bool isInt(Value *V, uint64_t N) {
    auto *C = dyn_cast_or_null<ConstantInt>(V);
    return C && C->equalsInt(N);
  }

  static Value *otherOperand(BinaryOperator *Op, Value *V) {
    if (Op->getOperand(0) == V)
      return Op->getOperand(1);
    if (Op->getOperand(1) == V)
      return Op->getOperand(0);
    return nullptr;
  }

  bool hasTwoInputs(PHINode *P) {
    return P->getNumIncomingValues() == 2 &&
           P->getBasicBlockIndex(Entry) >= 0 &&
           P->getBasicBlockIndex(Body) >= 0;
  }

  // An invariant address expression may be written inside the reduction
  // body, for example W[row * cols + col]. Accept only pure address math.
  bool matchInvariant(Value *V) {
    if (L.isLoopInvariant(V))
      return true;
    auto *I = cast<Instruction>(V);
    if (Invariants.contains(I))
      return true;
    switch (I->getOpcode()) {
    case Instruction::Add:
    case Instruction::Sub:
    case Instruction::Mul:
    case Instruction::SExt:
    case Instruction::ZExt:
    case Instruction::Trunc:
    case Instruction::GetElementPtr:
      break;
    default:
      return false;
    }
    for (Value *Operand : I->operands())
      if (!matchInvariant(Operand))
        return false;
    Invariants.insert(I);
    Matched.insert(I);
    return true;
  }

  bool isIndex(Value *V) {
    if (V == Index)
      return true;
    auto *Cast = dyn_cast<CastInst>(V);
    if (!Cast || !Cast->getType()->isIntegerTy(64) ||
        (Cast->getOpcode() != Instruction::SExt &&
         Cast->getOpcode() != Instruction::ZExt) ||
        Cast->getOperand(0) != Index)
      return false;
    Matched.insert(Cast);
    return true;
  }

  bool matchIndex(Value *V, Address &A) {
    if (isIndex(V))
      return true;
    auto *Sext = dyn_cast<SExtInst>(V);
    if (Sext && Sext->getType()->isIntegerTy(64) &&
        Sext->getOperand(0)->getType()->isIntegerTy(32)) {
      Matched.insert(Sext);
      V = Sext->getOperand(0);
    }
    auto *Add = dyn_cast<BinaryOperator>(V);
    if (!Add || Add->getOpcode() != Instruction::Add ||
        !(Add->getType()->isIntegerTy(64) ||
          (Add->getType()->isIntegerTy(32) && Add->hasNoSignedWrap())))
      return false;
    Value *Offset = nullptr;
    if (isIndex(Add->getOperand(0)))
      Offset = Add->getOperand(1);
    else if (isIndex(Add->getOperand(1)))
      Offset = Add->getOperand(0);
    if (!Offset || !matchInvariant(Offset))
      return false;
    A.Offset = Offset;
    Matched.insert(Add);
    return true;
  }

  bool matchOperand(Value *V, Address &A) {
    auto *Ext = dyn_cast<SExtInst>(V);
    auto *Load = Ext ? dyn_cast<LoadInst>(Ext->getOperand(0)) : nullptr;
    auto *GEP =
        Load ? dyn_cast<GetElementPtrInst>(Load->getPointerOperand()) : nullptr;
    if (!Ext || !Load || !GEP || Ext->getParent() != Body ||
        Load->getParent() != Body || GEP->getParent() != Body ||
        !Load->isSimple() || !Load->getType()->isIntegerTy(8) ||
        GEP->getPointerAddressSpace() != 0 ||
        !GEP->getSourceElementType()->isIntegerTy(8) ||
        GEP->getNumIndices() != 1 || !matchIndex(GEP->getOperand(1), A) ||
        !matchInvariant(GEP->getPointerOperand()))
      return false;
    A.Base = GEP->getPointerOperand();
    A.Element = GEP;
    Matched.insert(GEP);
    Matched.insert(Load);
    Matched.insert(Ext);
    return true;
  }

  Value *materialize(Value *V, IRBuilder<> &B) {
    if (L.isLoopInvariant(V))
      return V;
    if (Value *Cached = Cloned.lookup(V))
      return Cached;
    auto *I = cast<Instruction>(V);
    assert(Invariants.contains(I) && "address must be checked before lowering");
    Instruction *Copy = I->clone();
    for (unsigned J = 0; J < I->getNumOperands(); ++J)
      Copy->setOperand(J, materialize(I->getOperand(J), B));
    B.Insert(Copy);
    Cloned[V] = Copy;
    return Copy;
  }

  Value *lowerAddress(const Address &A, IRBuilder<> &B) {
    Value *Base = materialize(A.Base, B);
    if (!A.Offset)
      return Base;
    return B.CreateGEP(B.getInt8Ty(), Base, materialize(A.Offset, B),
                       "dot8.base");
  }

  Loop &L;
  BasicBlock *Header = nullptr;
  BasicBlock *Body = nullptr;
  BasicBlock *Entry = nullptr;
  BasicBlock *Exit = nullptr;
  PHINode *Index = nullptr;
  PHINode *Sum = nullptr;
  BinaryOperator *Inc = nullptr;
  BinaryOperator *Add = nullptr;
  Value *Length = nullptr;
  Value *Initial = nullptr;
  Address Left;
  Address Right;
  SmallPtrSet<Instruction *, 32> Matched;
  SmallPtrSet<Instruction *, 16> Invariants;
  DenseMap<Value *, Value *> Cloned;
};

// Combine three nested loops that form one reduction: two filter-position
// loops and a channel dot product. The scalar region survives as a fallback.
// Derive the alignment guard from the bases and channel count rather than
// checking each address or trusting the type of an int8 pointer.
class FusedReduction {
public:
  explicit FusedReduction(DotLoop &Dot) : Dot(Dot) {}

  bool match() {
    Loop *X = Dot.L.getParentLoop();
    Outer = X ? X->getParentLoop() : nullptr;
    if (!Outer || X->getSubLoops().size() != 1 ||
        Outer->getSubLoops().size() != 1 ||
        !isFilterLoop(*X) || !isFilterLoop(*Outer) ||
        !Outer->isLoopInvariant(Dot.Length) || isa<UndefValue>(Dot.Length))
      return false;

    auto *InnerResult = onlyExitValue(Dot.L);
    auto *XResult = onlyExitValue(*X);
    Result = onlyExitValue(*Outer);
    if (!InnerResult || !XResult || !Result ||
        InnerResult->getIncomingValue(0) != Dot.Sum)
      return false;

    auto *XSum = dyn_cast<PHINode>(XResult->getIncomingValue(0));
    auto *YSum = dyn_cast<PHINode>(Result->getIncomingValue(0));
    if (!isLoopPhi(XSum, *X) || !isLoopPhi(YSum, *Outer) ||
        XSum->getIncomingValueForBlock(X->getLoopPreheader()) != YSum ||
        YSum->getIncomingValueForBlock(Outer->getLoopLatch()) != XResult ||
        !DotLoop::isInt(YSum->getIncomingValueForBlock(Outer->getLoopPreheader()), 0))
      return false;

    Value *XUpdate = XSum->getIncomingValueForBlock(X->getLoopLatch());
    // Inlined dot-product calls have a local zero initial value, followed
    // by an add into the filter sum. A direct nested loop carries the sum.
    if (Dot.Initial == XSum) {
      if (XUpdate != InnerResult || !usedOnlyBy(XSum, {Dot.Sum, XResult}) ||
          !usedOnlyBy(InnerResult, {XSum}))
        return false;
    } else {
      auto *Add = dyn_cast<BinaryOperator>(XUpdate);
      if (!DotLoop::isInt(Dot.Initial, 0) || !Add ||
          Add->getOpcode() != Instruction::Add ||
          DotLoop::otherOperand(Add, XSum) != InnerResult ||
          !usedOnlyBy(Add, {XSum}) || !usedOnlyBy(XSum, {Add, XResult}) ||
          !usedOnlyBy(InnerResult, {Add}))
        return false;
    }
    if (!usedOnlyBy(YSum, {XSum, Result}) || !usedOnlyBy(XResult, {YSum}))
      return false;

    ABase = alignmentBase(Dot.Left);
    BBase = alignmentBase(Dot.Right);
    if (!ABase || !BBase)
      return false;

    // The accelerator state is live throughout this region. Prove that
    // nothing but the dot's own loads can touch memory or call other code,
    // and that the final sum is the only externally consumed value.
    for (BasicBlock *Block : Outer->blocks()) {
      if (Block->hasAddressTaken())
        return false;
      for (Instruction &I : *Block) {
        if (!Dot.Matched.contains(&I) &&
            (I.mayReadOrWriteMemory() || I.mayHaveSideEffects() || I.isEHPad() ||
             isa<CallBase, AllocaInst>(I)))
          return false;
        for (User *U : I.users()) {
          auto *Use = dyn_cast<Instruction>(U);
          if (!Use || (!Outer->contains(Use) && (&I != YSum || Use != Result)))
            return false;
        }
      }
    }
    return true;
  }

  void replace() {
    BasicBlock *Header = Outer->getHeader();
    BasicBlock *Entry = Outer->getLoopPreheader();
    BasicBlock *Exit = Result->getParent();
    Function *F = Header->getParent();
    LLVMContext &Context = F->getContext();
    Module &M = *F->getParent();

    auto *FastEntry = BasicBlock::Create(Context, "dot8.fused.entry", F, Header);
    auto *FastExit = BasicBlock::Create(Context, "dot8.fused.exit", F, Exit);
    ValueToValueMapTy Map;
    Map[Entry] = FastEntry;
    Map[Exit] = FastExit;

    IRBuilder<> B(Entry->getTerminator());
    // The guard must use the same values as the widened loads, even for IR
    // operands that may be undef. Freezing also keeps the guard harmless
    // when the original reduction would never have accessed an operand.
    Value *GuardA = B.CreateFreeze(ABase);
    Value *GuardB = ABase == BBase ? GuardA : B.CreateFreeze(BBase);
    Value *Length = B.CreateFreeze(Dot.Length);
    if (!isa<Constant>(ABase))
      Map[ABase] = GuardA;
    if (!isa<Constant>(BBase))
      Map[BBase] = GuardB;
    if (!isa<Constant>(Dot.Length))
      Map[Dot.Length] = Length;

    for (const BasicBlock *Block : Outer->blocks())
      Map[Block] = CloneBasicBlock(Block, Map, ".dot8", F);
    for (const BasicBlock *Block : Outer->blocks())
      for (Instruction &I : *cast<BasicBlock>(Map[Block]))
        RemapInstruction(&I, Map, RF_NoModuleLevelChanges | RF_IgnoreMissingLocals);

    B.SetInsertPoint(FastEntry);
    auto *Clear = FunctionType::get(B.getVoidTy(), false);
    B.CreateCall(M.getOrInsertFunction("__dot8_clear", Clear));
    B.CreateBr(cast<BasicBlock>(Map[Header]));

    auto *DotAdd = cast<BinaryOperator>(Map[Dot.Add]);
    B.SetInsertPoint(DotAdd);
    auto *A = B.CreateAlignedLoad(B.getInt64Ty(), Map[Dot.Left.Element], Align(8));
    auto *C = B.CreateAlignedLoad(B.getInt64Ty(), Map[Dot.Right.Element], Align(8));
    auto *Mac = FunctionType::get(B.getVoidTy(), {B.getInt64Ty(), B.getInt64Ty()}, false);
    B.CreateCall(M.getOrInsertFunction("__dot8_mac", Mac), {A, C});
    auto *Product = cast<Instruction>(DotLoop::otherOperand(DotAdd, Map[Dot.Sum]));
    DotAdd->replaceAllUsesWith(Map[Dot.Sum]);
    DotAdd->eraseFromParent();
    RecursivelyDeleteTriviallyDeadInstructions(Product);
    auto *Inc = cast<BinaryOperator>(Map[Dot.Inc]);
    unsigned StepOperand = Inc->getOperand(0) == Map[Dot.Index] ? 1 : 0;
    Inc->setOperand(StepOperand, B.getInt32(8));

    B.SetInsertPoint(FastExit);
    auto *Read = FunctionType::get(B.getInt32Ty(), false);
    Value *Sum = B.CreateCall(M.getOrInsertFunction("__dot8_read", Read));
    B.CreateBr(Exit);
    Result->addIncoming(Sum, FastExit);

    B.SetInsertPoint(Entry->getTerminator());
    Value *AAddress = B.CreatePtrToInt(GuardA, B.getInt64Ty());
    Value *BAddress = B.CreatePtrToInt(GuardB, B.getInt64Ty());
    Value *Bits = B.CreateOr(B.CreateOr(AAddress, BAddress), B.CreateZExt(Length, B.getInt64Ty()));
    Value *Aligned = B.CreateICmpEQ(B.CreateAnd(Bits, B.getInt64(7)), B.getInt64(0));
    Value *Positive = B.CreateICmpSGT(Length, B.getInt32(0));
    B.CreateCondBr(B.CreateAnd(Positive, Aligned, "dot8.fused.ready"), FastEntry, Header);
    Entry->getTerminator()->eraseFromParent();
  }

private:
  static bool isFilterLoop(Loop &L) {
    BasicBlock *Entry = L.getLoopPreheader();
    BasicBlock *Latch = L.getLoopLatch();
    auto *Branch = dyn_cast<ConditionalBranch>(L.getHeader()->getTerminator());
    if (!Entry || !Latch || !isa<UnconditionalBranch>(Entry->getTerminator()) ||
        !Branch || Branch->getNumSuccessors() != 2 || L.getExitingBlock() != L.getHeader())
      return false;
    auto *Test = dyn_cast<ICmpInst>(Branch->getCondition());
    return Test && (DotLoop::isInt(Test->getOperand(0), 3) ||
                    DotLoop::isInt(Test->getOperand(1), 3));
  }

  static PHINode *onlyExitValue(Loop &L) {
    BasicBlock *Exit = L.getUniqueExitBlock();
    if (!Exit || Exit->getSinglePredecessor() != L.getHeader())
      return nullptr;
    auto *P = dyn_cast<PHINode>(&Exit->front());
    return P && P->getType()->isIntegerTy(32) && !isa<PHINode>(P->getNextNode()) ? P : nullptr;
  }

  static bool isLoopPhi(PHINode *P, Loop &L) {
    return P && P->getParent() == L.getHeader() && P->getNumIncomingValues() == 2 &&
           P->getBasicBlockIndex(L.getLoopPreheader()) >= 0 &&
           P->getBasicBlockIndex(L.getLoopLatch()) >= 0;
  }

  static bool usedOnlyBy(Value *V, ArrayRef<Value *> Users) {
    return llvm::all_of(V->users(), [&](User *U) { return llvm::is_contained(Users, U); });
  }

  Value *alignmentBase(const Address &A) const {
    if (A.Offset || !Dot.L.isLoopInvariant(A.Base) || isa<UndefValue>(A.Base))
      return nullptr;
    if (Outer->isLoopInvariant(A.Base))
      return A.Base;
    auto *GEP = dyn_cast<GetElementPtrInst>(A.Base);
    if (!GEP || GEP->getNumIndices() != 1 || GEP->getPointerAddressSpace() != 0 ||
        !GEP->getSourceElementType()->isIntegerTy(8) ||
        isa<UndefValue>(GEP->getPointerOperand()) ||
        !Outer->isLoopInvariant(GEP->getPointerOperand()))
      return nullptr;
    Value *Offset = GEP->getOperand(1);
    if (auto *Cast = dyn_cast<SExtInst>(Offset))
      Offset = Cast->getOperand(0);
    auto *Mul = dyn_cast<BinaryOperator>(Offset);
    return Mul && Mul->getOpcode() == Instruction::Mul &&
                   DotLoop::otherOperand(Mul, Dot.Length)
               ? GEP->getPointerOperand() : nullptr;
  }

  DotLoop &Dot;
  Loop *Outer = nullptr;
  PHINode *Result = nullptr;
  Value *ABase = nullptr;
  Value *BBase = nullptr;
};

bool hasExplicitInstructions(Function &F) {
  for (BasicBlock &B : F)
    for (Instruction &I : B)
      if (auto *Call = dyn_cast<CallBase>(&I)) {
        if (Call->isInlineAsm())
          return true;
        if (Function *Callee = Call->getCalledFunction())
          if (Callee->getName() == "__dot8_clear" ||
              Callee->getName() == "__dot8_mac" ||
              Callee->getName() == "__dot8_read")
            return true;
      }
  return false;
}

} // namespace

inline bool recognizeDot8Loops(llvm::Module &M,
                               llvm::FunctionAnalysisManager &FAM) {
  using namespace llvm;
  auto *I32 = Type::getInt32Ty(M.getContext());
  auto *Ptr = PointerType::getUnqual(M.getContext());
  auto *Ty = FunctionType::get(I32, {Ptr, Ptr, I32, I32}, false);
  Function *Helper = M.getFunction("__dot8_i8_dot");
  if (M.getNamedValue("__dot8_i8_dot") &&
      (!Helper || !Helper->isDeclaration() || Helper->getFunctionType() != Ty ||
       Helper->getCallingConv() != CallingConv::C))
    return false;

  bool Changed = false;
  for (Function &F : M) {
    if (F.isDeclaration() || F.getName().starts_with("__dot8_") ||
        F.hasFnAttribute(Attribute::OptimizeNone) ||
        F.hasFnAttribute(Attribute::Memory) ||
        F.hasFnAttribute(Attribute::Speculatable) || hasExplicitInstructions(F))
      continue;

    SmallPtrSet<BasicBlock *, 4> Fused;
    bool Replaced;
    do {
      Replaced = false;
      LoopInfo &LI = FAM.getResult<LoopAnalysis>(F);
      for (Loop *L : LI.getLoopsInPreorder()) {
        DotLoop Dot(*L);
        if (!Dot.match())
          continue;
        FusedReduction Reduction(Dot);
        if (!Fused.contains(L->getHeader()) && Reduction.match()) {
          Fused.insert(L->getHeader());
          Reduction.replace();
          FAM.invalidate(F, PreservedAnalyses::none());
          Replaced = Changed = true;
          break;
        }
        if (!Helper) {
          Helper = Function::Create(Ty, Function::ExternalLinkage,
                                    "__dot8_i8_dot", M);
          Helper->addRetAttr(Attribute::SExt);
          Helper->addParamAttr(2, Attribute::SExt);
          Helper->addParamAttr(3, Attribute::SExt);
          Helper->addFnAttr(Attribute::NoUnwind);
        }
        Dot.replace(*Helper);
        FAM.invalidate(F, PreservedAnalyses::none());
        Replaced = Changed = true;
        break;
      }
    } while (Replaced);
  }
  return Changed;
}

#endif
