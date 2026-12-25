// Offline only. Data file must be an authorized, anonymized historical projection, never a CI fixture with real data.
import {readFileSync,statSync} from "node:fs"
import {evaluarHistorico} from "../src/lib/aprendizaje-piloto.ts"
try{
 if(process.env.CI)throw Error("No ejecutar con histórico real en CI")
 if(process.argv.length!==3)throw Error("Uso: node --experimental-strip-types scripts/d008-evaluar.mjs /ruta/privada/historico.json")
 const ruta=process.argv[2]
 if(statSync(ruta).size>32*1024*1024)throw Error("Archivo demasiado grande")
 const resultado=evaluarHistorico(JSON.parse(readFileSync(ruta,"utf8")))
 console.log(JSON.stringify(resultado,null,2))
}catch(e){console.error("Evaluación no realizada:",e instanceof Error&&e.message.startsWith("ENOENT")?"Archivo inexistente":e instanceof SyntaxError?"JSON inválido":e instanceof Error?e.message:"Error");process.exitCode=1}
