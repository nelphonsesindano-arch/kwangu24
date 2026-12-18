import re
RX_PREV=set("(,=:[!&|?{};+-*%<>~^")
def skip_literal(s,i):
    c=s[i]
    if c in "'\"":
        j=i+1
        while s[j]!=c: j+=2 if s[j]=="\\" else 1
        return j+1
    if c=="`":
        j=i+1
        while s[j]!="`":
            if s[j]=="\\": j+=2
            elif s[j]=="$" and s[j+1]=="{": j=match_brace(s,j+1)+1
            else: j+=1
        return j+1
    if c=="/" and s[i+1]=="/":
        j=s.find("\n",i);return len(s) if j<0 else j
    if c=="/" and s[i+1]=="*": return s.index("*/",i)+2
    if c=="/":
        k=i-1
        while k>=0 and s[k] in " \t\n": k-=1
        prev=s[k] if k>=0 else "("
        w=re.search(r"(\w+)$",s[max(0,k-8):k+1])
        if prev in RX_PREV or (w and w.group(1) in("return","typeof","case")):
            j=i+1;cls=False
            while True:
                if s[j]=="\\": j+=2;continue
                if s[j]=="[": cls=True
                elif s[j]=="]": cls=False
                elif s[j]=="/" and not cls: break
                j+=1
            j+=1
            while j<len(s) and s[j].isalpha(): j+=1
            return j
    return None
def match_brace(s,i):
    d=0;j=i
    while j<len(s):
        n=skip_literal(s,j)
        if n is not None: j=n;continue
        ch=s[j]
        if ch in "{([": d+=1
        elif ch in "})]":
            d-=1
            if d==0: return j
        j+=1
    raise ValueError("non fermée")
def stmt_end(s,i):
    d=0;j=i
    while j<len(s):
        n=skip_literal(s,j)
        if n is not None: j=n;continue
        ch=s[j]
        if ch in "{([": d+=1
        elif ch in "})]": d-=1
        elif ch==";" and d==0: return j+1
        j+=1
    return j
def members(s,o):
    end=match_brace(s,o);out=[];j=o+1
    while j<end:
        while j<end and s[j] in " \t\n,": j+=1
        if j>=end: break
        m=re.match(r"(?:async\s+)?(\w+)\s*(\(|:)",s[j:j+80])
        if not m: raise ValueError("membre illisible : "+s[j:j+60])
        k=j+m.end()-1;d=0
        while k<end:
            n=skip_literal(s,k)
            if n is not None: k=n;continue
            ch=s[k]
            if ch in "{([": d+=1
            elif ch in "})]": d-=1
            elif ch=="," and d==0: break
            k+=1
        out.append((m.group(1),j,k));j=k
    return out
