#include "LowerIntrinsics.h"
#include "RecognizeDot.h"

#include "llvm/ADT/STLExtras.h"
#include "llvm/Config/llvm-config.h"
#include "llvm/IR/PassManager.h"
#include "llvm/Passes/PassBuilder.h"
#if __has_include("llvm/Plugins/PassPlugin.h")
#include "llvm/Plugins/PassPlugin.h"
#else
#include "llvm/Passes/PassPlugin.h"
#endif
#include "llvm/TargetParser/Triple.h"

namespace {
bool routeDot8CallsToDispatcher(llvm::Module &M) {
  using namespace llvm;
  Function *Generic = M.getFunction("__dot8_i8_dot");
  Function *Dispatch = M.getFunction("__dot8_i8_dot_dispatch");
  if (!Generic || !Generic->isDeclaration() || !Dispatch ||
      !Dispatch->hasLocalLinkage() ||
      Dispatch->isDeclaration() ||
      !Dispatch->hasFnAttribute(Attribute::AlwaysInline) ||
      Generic->getCallingConv() != CallingConv::C ||
      Dispatch->getCallingConv() != CallingConv::C ||
      Generic->getFunctionType() != Dispatch->getFunctionType())
    return false;

  bool Changed = false;
  for (User *Use : llvm::make_early_inc_range(Generic->users())) {
    auto *Call = dyn_cast<CallInst>(Use);
    if (!Call || Call->getCalledFunction() != Generic ||
        Call->getCallingConv() != CallingConv::C || Call->getFunction() == Dispatch ||
        Call->isMustTailCall())
      continue;
    Call->setCalledFunction(Dispatch);
    Changed = true;
  }
  return Changed;
}

class Dot8Pass : public llvm::PassInfoMixin<Dot8Pass> {
public:
  llvm::PreservedAnalyses run(llvm::Module &M, llvm::ModuleAnalysisManager &AM) {
    if (llvm::Triple(M.getTargetTriple()).getArch() != llvm::Triple::riscv64 ||
        !M.getDataLayout().isLittleEndian())
      return llvm::PreservedAnalyses::all();

    auto &FAM = AM.getResult<llvm::FunctionAnalysisManagerModuleProxy>(M)
                    .getManager();
    bool Changed = recognizeDot8Loops(M, FAM);
    Changed |= routeDot8CallsToDispatcher(M);
    Changed |= lowerDot8Intrinsics(M);
    return Changed ? llvm::PreservedAnalyses::none()
                   : llvm::PreservedAnalyses::all();
  }
};
} // namespace

extern "C" LLVM_ATTRIBUTE_WEAK llvm::PassPluginLibraryInfo
llvmGetPassPluginInfo() {
  return {LLVM_PLUGIN_API_VERSION, "RocketDOT8", LLVM_VERSION_STRING,
          [](llvm::PassBuilder &PB) {
            PB.registerPipelineParsingCallback(
                [](llvm::StringRef Name, llvm::ModulePassManager &PM,
                   llvm::ArrayRef<llvm::PassBuilder::PipelineElement>) {
                  if (Name != "dot8")
                    return false;
                  PM.addPass(Dot8Pass());
                  return true;
                });
          }};
}
