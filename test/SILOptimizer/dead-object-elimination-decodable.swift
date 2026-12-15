// RUN: %target-swift-frontend -emit-sil -O -sil-verify-all -parse-as-library -module-name M -Xllvm -sil-disable-pass=function-signature-opts %s | %FileCheck %s

// CHECK-LABEL: sil @$s1M1SV4fromACs7Decoder_p_tKcfC :
// CHECK:         alloc_stack {{.*}}$S{{( |$)}}
// CHECK-LABEL: } // end sil function '$s1M1SV4fromACs7Decoder_p_tKcfC'
public struct S: Decodable {
  public var f0: Double?
  public var f1: [Int]?
  public var f2: String?
  public var f3: Int?
  public var f4: Double?
  public var f5: [Int]?
  public var f6: String?
  public var f7: Int?
  public var f8: Double?
  public var f9: [Int]?
  public var f10: String?
  public var f11: Int?
  public var f12: Double?
  public var f13: [Int]?
  public var f14: String?
  public var f15: Int?
}
