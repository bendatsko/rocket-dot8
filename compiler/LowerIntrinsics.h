#ifndef ROCKET_DOT8_LOWER_INTRINSICS_H
#define ROCKET_DOT8_LOWER_INTRINSICS_H

#include "llvm/ADT/SmallVector.h"
#include "llvm/IR/IRBuilder.h"
#include "llvm/IR/InlineAsm.h"
#include "llvm/IR/Module.h"
#include "llvm/Support/ErrorHandling.h"
#include "llvm/TargetParser/Triple.h"

inline bool lowerDot8Intrinsics(llvm::Module &M) {
  using namespace llvm;
  LLVMContext &Context = M.getContext();
  Type *I64 = Type::getInt64Ty(Context);
  Type *I32 = Type::getInt32Ty(Context);
  FunctionType *Clear = FunctionType::get(Type::getVoidTy(Context), false);
  FunctionType *Mac = FunctionType::get(Type::getVoidTy(Context), {I64, I64}, false);
  FunctionType *Read = FunctionType::get(I32, false);
  const struct {
    const char *Name;
    FunctionType *Type;
    const char *Assembly;
    const char *Constraints;
  } Operations[] = {
      {"__dot8_clear", Clear, ".insn r 0x0B, 0, 0, x0, x0, x0", "~{memory}"},
      {"__dot8_mac", Mac, ".insn r 0x0B, 3, 1, x0, $0, $1", "r,r,~{memory}"},
      {"__dot8_read", Read, ".insn r 0x0B, 4, 2, $0, x0, x0", "=r,~{memory}"},
  };
  bool Changed = false;
  for (const auto &Op : Operations) {
    GlobalValue *Symbol = M.getNamedValue(Op.Name);
    if (!Symbol)
      continue;

    const Triple Target(M.getTargetTriple());
    if (!Target.isRISCV64() || !Target.isLittleEndian())
      report_fatal_error("DOT8 intrinsics require little-endian RV64");

    auto *Declaration = dyn_cast<Function>(Symbol);
    if (!Declaration || !Declaration->isDeclaration() ||
        Declaration->getFunctionType() != Op.Type ||
        Declaration->getCallingConv() != CallingConv::C)
      report_fatal_error(Twine("invalid DOT8 intrinsic declaration: ") + Op.Name);

    // Side effects and a memory clobber keep accesses to the hidden
    // accumulator ordered with one another and with calls around the region.
    // The clobber acts at compile time.
    InlineAsm *Assembly = InlineAsm::get(Op.Type, Op.Assembly, Op.Constraints, true);
    while (!Declaration->use_empty()) {
      auto *Call = dyn_cast<CallInst>(*Declaration->user_begin());
      if (!Call || Call->getCalledOperand() != Declaration ||
          Call->getFunctionType() != Op.Type ||
          Call->getCallingConv() != CallingConv::C || Call->isMustTailCall() ||
          Call->hasOperandBundles())
        report_fatal_error(Twine("DOT8 intrinsic requires a direct call: ") + Op.Name);

      SmallVector<Value *, 2> Args;
      for (Value *Argument : Call->args())
        Args.push_back(Argument);
      IRBuilder<> Builder(Call);
      Builder.SetCurrentDebugLocation(Call->getDebugLoc());
      auto *Replacement = Builder.CreateCall(Op.Type, Assembly, Args);
      if (!Call->getType()->isVoidTy())
        Call->replaceAllUsesWith(Replacement);
      Call->eraseFromParent();
    }
    Declaration->eraseFromParent();
    Changed = true;
  }
  return Changed;
}

#endif
