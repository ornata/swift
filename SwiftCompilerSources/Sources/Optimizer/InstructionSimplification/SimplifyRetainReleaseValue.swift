//===--- SimplifyRetainReleaseValue.swift ---------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2014 - 2023 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
// See https://swift.org/CONTRIBUTORS.txt for the list of Swift project authors
//
//===----------------------------------------------------------------------===//

import SIL

extension RetainValueInst : Simplifiable, SILCombineSimplifiable {
  func simplify(_ context: SimplifyContext) {

    // Remove pairs of
    // ```
    //   release_value %0   // the release is before the retain!
    //   retain_value %0
    // ```
    // which sometimes the ARC optimizations cannot do.
    //
    if optimizeReleaseRetainPair(context) {
      return
    }

    // Replace
    // ```
    //   %1 = enum #E.A, %0
    //   retain_value %1
    // ```
    // with
    // ```
    //   %1 = enum #E.A, %0   // maybe dead
    //   retain_value %0
    // ```
    replaceOperandWithPayloadOfEnum(context)

    // Remove if the operand is trivial (but not necessarily its type), e.g.
    // ```
    //   %1 = value_to_bridge_object %0 : $UInt64
    //   retain_value %1 : $Builtin.BridgeObject
    // ```
    if removeIfOperandIsTrivial(context) {
      return
    }

    // Replace e.g.
    // ```
    //   retain_value %1 : $SomeClass
    // ```
    // with
    // ```
    //   strong_retain %1 : $SomeClass
    // ```
    replaceWithStrongOrUnownedRetain(context)
  }
}

extension ReleaseValueInst : Simplifiable, SILCombineSimplifiable {
  func simplify(_ context: SimplifyContext) {

    // Replace
    // ```
    //   %1 = enum #E.A, %0
    //   release_value %1
    // ```
    // with
    // ```
    //   %1 = enum #E.A, %0   // maybe dead
    //   release_value %0
    // ```
    replaceOperandWithPayloadOfEnum(context)

    // When it is likely to be smaller in code size, replace
    // ```
    //   %3 = struct $S (%1, %2)    // no deinit; at least half the operands trivial, e.g. %2 = none
    //   release_value %3           // the only use of %3, debug uses aside
    // ```
    // with
    // ```
    //   release_value %1
    // ```
    if splitReleaseOfAggregate(context) {
      return
    }

    // Remove if the operand is trivial (but not necessarily its type), e.g.
    // ```
    //   %1 = value_to_bridge_object %0 : $UInt64
    //   release_value %1 : $Builtin.BridgeObject
    // ```
    if removeIfOperandIsTrivial(context) {
      return
    }

    // Replace e.g.
    // ```
    //   release_value %1 : $SomeClass
    // ```
    // with
    // ```
    //   release_value %1 : $SomeClass
    // ```
    replaceWithStrongOrUnownedRelease(context)
  }
}

private extension RetainValueInst {
  func optimizeReleaseRetainPair(_ context: SimplifyContext) -> Bool {
    if let prevInst = self.previous,
       let release = prevInst as? ReleaseValueInst,
       release.value == self.value {
      context.erase(instruction: release)
      context.erase(instruction: self)
      return true
    }
    return false
  }

  func replaceWithStrongOrUnownedRetain(_ context: SimplifyContext) {
    if value.type.isReferenceCounted(in: parentFunction) {
      let builder = Builder(before: self, context)
      if value.type.isUnownedStorageType {
        builder.createUnownedRetain(operand: value)
      } else {
        builder.createStrongRetain(operand: value)
      }
      context.erase(instruction: self)
    }
  }
}

private extension ReleaseValueInst {
  func splitReleaseOfAggregate(_ context: SimplifyContext) -> Bool {
    guard let aggregate = operand.value as? SingleValueInstruction,
      aggregate is StructInst || aggregate is TupleInst,
      !aggregate.type.isValueTypeWithDeinit,
      aggregate.uses.allSatisfy({
        $0.instruction == self || ($0.instruction is DebugValueInst && !context.preserveDebugInfo)
      })
    else {
      return false
    }
    // Decide whether to split the release. Split only if at least half the operands are trivial.
    //
    // Splitting replaces the release of the whole struct with one release per non-trivial
    // operand. A large struct is otherwise released by a single call to an outlined destroy.
    // Therefore, splitting is only smaller when
    // a) few operands are non-trivial, or
    // b) several paths release partly built values of the same struct and share the releases.
    //
    // (b) shows up on the error paths of a synthesized `init(from:)`.
    let nonTrivial = aggregate.operands.values.filter { !$0.isTrivial(context) }
    guard 2 * nonTrivial.count <= aggregate.operands.count else {
      return false
    }
    let builder = Builder(before: self, context)
    for value in nonTrivial {
      builder.createReleaseValue(operand: value)
    }
    context.erase(instructionIncludingAllUsers: aggregate)
    return true
  }

  func replaceWithStrongOrUnownedRelease(_ context: SimplifyContext) {
    if value.type.isReferenceCounted(in: parentFunction) {
      let builder = Builder(before: self, context)
      if value.type.isUnownedStorageType {
        builder.createUnownedRelease(operand: value)
      } else {
        builder.createStrongRelease(operand: value)
      }
      context.erase(instruction: self)
    }
  }
}

private extension UnaryInstruction {
  func replaceOperandWithPayloadOfEnum(_ context: SimplifyContext) {
    if let e = operand.value as? EnumInst,
       !e.type.isValueTypeWithDeinit,
       let payload = e.payload {
      operand.set(to: payload, context)
    }
  }

  func removeIfOperandIsTrivial(_ context: SimplifyContext) -> Bool {
    if operand.value.isTrivial(context) {
      context.erase(instruction: self)
      return true
    }
    return false
  }
}
