import {describe,it,expect} from "vitest"
import {sameExecutionInputs,type ExecutionInputs} from "./d005-execution-inputs"
describe("D005 execution input binding",()=>{
 const a={company:{} as File,counterparty:{} as File,template:{},account:"a",party:"p",period:"December",group:"g"} satisfies ExecutionInputs
 it("accepts only identical input identities",()=>expect(sameExecutionInputs(a,{...a})).toBe(true))
 it("rejects each changed input even when a replacement file has the same name",()=>{
  for(const change of [{company:{} as File},{counterparty:{} as File},{template:{}},{account:"b"},{party:"q"},{period:"January"},{group:"other"}])expect(sameExecutionInputs(a,{...a,...change})).toBe(false)
  expect(sameExecutionInputs(null,a)).toBe(false)
 })
})
