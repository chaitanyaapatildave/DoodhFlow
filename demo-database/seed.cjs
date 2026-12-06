const fs = require('node:fs');
const assert = require('node:assert/strict');
const B='demo_business_001', P='doodhflow', root=`businesses/${B}`;
const rows=[]; const stamp=new Date('2026-11-30T18:30:00Z');
const add=(path,data)=>rows.push({path,data:{businessId:B,isDemo:true,createdAt:stamp,updatedAt:stamp,createdBy:'demo_seed',status:'active',...data}});
const sub=(c,id,d)=>add(`${root}/${c}/${id}`,d);
add(root,{businessName:'Shree Milk Dairy',currency:'INR',timezone:'Asia/Kolkata',language:'en',holidayCutoff:'20:00',billingDay:1});
const products=[['cow','Cow Milk','litre',6000],['buffalo','Buffalo Milk','litre',7500],['paneer','Paneer','kg',32000],['dahi','Dahi','kg',8000]];
for(const [id,name,unit,ratePaise] of products){sub('products',id,{name,unit,ratePaise});sub('rates',id+'_20261101',{productId:id,ratePaise,effectiveDate:'2026-11-01'});}
sub('users','demo_owner',{role:'owner',name:'Demo Owner',authLinked:false});
for(let j=1;j<=3;j++){let id=`milkman_${j}`;sub('milkmen',id,{name:`Demo Milkman ${j}`,routeId:`route_${j}`});sub('users',id,{role:'milkman',name:`Demo Milkman ${j}`,authLinked:false});sub('routes',`route_${j}`,{name:`Demo Area ${j}`,milkmanId:id});}
const names=['Rahul Patil','Amit Deshmukh','Priya Jadhav','Sneha Kulkarni','Rohan Shinde'];
for(let i=1;i<=25;i++){
 const id=`customer_${String(i).padStart(3,'0')}`, j=(i-1)%3+1, milkmanId=`milkman_${j}`, productId=i%2?'cow':'buffalo', ratePaise=i%2?6000:7500, ml=i%3===0?1500:1000;
 const name=i<=5?names[i-1]:`Demo Customer ${i}`;
 sub('customers',id,{name,phone:null,address:`Demo address ${i}`,area:`Demo Area ${j}`,dailyQuantityMl:ml,productId,ratePaise,milkmanId,deliveryStartDate:'2026-11-01',language:'en'});
 sub('users',id,{name,role:'customer',customerId:id,authLinked:false});
 let deliveredMl=0, regular=0, extra=0;
 if(i%5===0)sub('holidays',`${id}_nov10`,{customerId:id,startDate:'2026-11-10',endDate:'2026-11-11',status:'approved'});
 for(let d=1;d<=30;d++){
  const date=`2026-11-${String(d).padStart(2,'0')}`, status=i%5===0&&[10,11].includes(d)?'holiday':i%7===0&&d===20?'missed':'delivered';
  const quantityMl=status==='delivered'?ml:0; deliveredMl+=quantityMl;regular+=quantityMl*ratePaise/1000;
  sub('deliveries',`${id}_${date}`,{customerId:id,milkmanId,productId,date,scheduledQuantityMl:ml,deliveredQuantityMl:quantityMl,ratePaise,status});
 }
 if(i%3===0){extra=16000;sub('extraOrders',`${id}_nov15`,{customerId:id,productId:'paneer',quantityGrams:500,ratePaise:32000,totalPaise:extra,deliveryDate:'2026-11-15',status:'completed'});}
 const totalPaise=regular+extra, paidPaise=i%3===0?totalPaise:i%3===1?Math.floor(totalPaise/2):0, invoiceId=`${id}_2026-11`;
 sub('invoices',invoiceId,{customerId:id,invoiceNumber:`DEMO-202611-${i}`,period:'2026-11',deliveredQuantityMl:deliveredMl,regularPaise:regular,extraPaise:extra,totalPaise,paidPaise,outstandingPaise:totalPaise-paidPaise,status:'finalized',paymentStatus:paidPaise===totalPaise?'paid':paidPaise?'partial':'unpaid'});
 if(paidPaise)sub('payments',`${invoiceId}_payment`,{customerId:id,invoiceId,amountPaise:paidPaise,method:'demo_manual',reference:`DEMO-${i}`,status:'verified',simulated:true});
 sub('notifications',`${id}_bill`,{customerId:id,eventType:'invoice_generated',invoiceId,status:'unread',simulated:true});
 if(i===1)sub('auditLogs','demo_example',{action:'demo_seed',entityId:id});
}
assert.equal(rows.filter(r=>r.path.includes('/deliveries/')).length,750);
assert.equal(new Set(rows.map(r=>r.path)).size,rows.length);
for(const {data} of rows.filter(r=>r.path.includes('/invoices/')))assert.equal(data.totalPaise,data.paidPaise+data.outstandingPaise);
const counts={};for(const {path} of rows){const parts=path.split('/');const k=parts.length===2?'businesses':parts[2];counts[k]=(counts[k]||0)+1;}
console.log(counts,`Total: ${rows.length}`);
async function main(){
 if(!process.argv.includes('--apply')){fs.writeFileSync('demo-data.json',JSON.stringify(rows,null,2));console.log('Dry run only; no cloud writes.');return;}
 if(process.env.FIRESTORE_EMULATOR_HOST)throw Error('Unset FIRESTORE_EMULATOR_HOST to seed the cloud.');
 const key=JSON.parse(fs.readFileSync(process.env.GOOGLE_APPLICATION_CREDENTIALS,'utf8'));if(key.project_id!==P)throw Error('Credential project must be doodhflow');
 const {initializeApp,cert}=require('firebase-admin/app');const {getFirestore}=require('firebase-admin/firestore');
 const db=getFirestore(initializeApp({credential:cert(key),projectId:P}));
 const existing=await db.doc(root).get();if(existing.exists&&existing.data().isDemo!==true)throw Error('Existing business is not explicitly marked demo; refusing to write.');
 for(let i=0;i<rows.length;i+=200){const group=rows.slice(i,i+200), batch=db.batch();for(const r of group)batch.set(db.doc(r.path),r.data,{merge:true});await batch.commit();console.log(`Committed ${Math.min(i+200,rows.length)}/${rows.length}`);}
 console.log('Demo seed complete. No Auth accounts or security rules changed.');
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
