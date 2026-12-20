export function rangoPagina(total:number,pagina:number,tamano:number){
 const paginas=Math.max(1,Math.ceil(total/tamano)),actual=Math.max(0,Math.min(pagina,paginas-1))
 return {pagina:actual,paginas,desde:actual*tamano,hasta:Math.min(total,(actual+1)*tamano)}
}
type Pagina<T>={data:T[]|null;error:unknown;count:number|null}
export async function leerPaginas<T extends {id:string}>(fetcher:(desde:number,hasta:number)=>Promise<Pagina<T>>,size=500,max=100000){
 const rows:T[]=[],ids=new Set<string>();let expected:number|null=null
 try{
  while(rows.length<max){
   const r=await fetcher(rows.length,rows.length+size-1)
   if(r.error||!r.data||r.count===null||r.count>max||r.count<0)return {rows,complete:false}
   if(expected===null)expected=r.count
   if(expected!==r.count)return {rows,complete:false}
   for(const x of r.data){if(!x.id||ids.has(x.id))return {rows,complete:false};ids.add(x.id);rows.push(x)}
   if(rows.length===expected)return {rows,complete:true}
   if(!r.data.length||rows.length>expected)return {rows,complete:false}
  }
 }catch{return {rows,complete:false}}
 return {rows,complete:false}
}
