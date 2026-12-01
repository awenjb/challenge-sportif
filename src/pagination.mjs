// Supabase applies a per-response row limit. Read until an empty page, not
// merely a short page, so lower configured limits also work.
export async function fetchAllRows(fetchPage, pageSize=250, isCurrent=()=>true){
 const rows=[];
 while(isCurrent()){
  const {data,error}=await fetchPage(rows.length,rows.length+pageSize-1);
  if(error)throw error;
  if(!isCurrent())return {data:[],error:null};
  if(!Array.isArray(data))throw Error('Réponse de données invalide');
  if(!data.length)return {data:rows,error:null};
  rows.push(...data);
 }
 return {data:[],error:null};
}
