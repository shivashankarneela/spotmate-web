import {createClient} from 'npm:@supabase/supabase-js@2.49.8';

const url = Deno.env.get('SUPABASE_URL')!;
const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const anonKey = Deno.env.get('SUPABASE_ANON_KEY')!;
const authOptions = {auth:{persistSession:false,autoRefreshToken:false}};
const admin = createClient(url, serviceKey, authOptions);
const cors = {
  'Access-Control-Allow-Origin':'*',
  'Access-Control-Allow-Methods':'POST, OPTIONS',
  'Access-Control-Allow-Headers':'authorization, apikey, content-type, x-client-info',
  'Cache-Control':'no-store',
};
const respond = (value:object,status=200)=>Response.json(value,{status,headers:cors});
const denied = ()=>respond({ok:false,message:'Unable to reset PASS KEY. Check your password.'},401);

Deno.serve(async (req) => {
  if(req.method==='OPTIONS') return new Response(null,{headers:cors});
  if(req.method!=='POST') return respond({ok:false},405);
  try {
    const jwt = req.headers.get('authorization')?.replace(/^Bearer\s+/i,'');
    if(!jwt) return denied();
    const {data:{user},error:userError} = await admin.auth.getUser(jwt);
    if(userError || !user || !user.email) return denied();

    const data = await req.json();
    const password = data?.password;
    const newKey = data?.new_key;
    const deviceDigest = data?.device_digest;
    if(typeof password!=='string' || password.length===0 || password.length>1024 ||
       typeof newKey!=='string' || !/^[0-9]{6}$/.test(newKey) ||
       typeof deviceDigest!=='string' || !/^[a-f0-9]{64}$/.test(deviceDigest))
      return respond({ok:false,message:'A six-digit PASS KEY and current password are required.'},400);

    // Reauthenticate with Supabase Auth. Never trust merely having an active JWT.
    const auth = createClient(url,anonKey,authOptions);
    const verified = await auth.auth.signInWithPassword({email:user.email,password});
    if(verified.error || verified.data.user?.id !== user.id) return denied();
    // The temporary password-verification session must not remain active.
    await auth.auth.signOut({scope:'local'});

    // Rotation and device revocation are a single database transaction.
    const {error} = await admin.rpc('reset_orbyx_pass_key_for_user',{
      p_user_id:user.id,p_new_key:newKey,p_device_digest:deviceDigest,
    });
    if(error) return respond({ok:false,
      message:'The new PASS KEY must differ from the old one. Try another.'},409);
    return respond({ok:true});
  } catch {
    return respond({ok:false,message:'PASS KEY reset is temporarily unavailable.'},503);
  }
});
