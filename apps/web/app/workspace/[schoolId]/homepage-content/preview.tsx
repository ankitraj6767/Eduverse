'use client';

import {useId,useState} from 'react';
import type {SchoolHomepageBlock} from '../../../../lib/school-homepage-contracts';
import {SchoolHomepageBlocks} from '../../../schools/school-homepage-blocks';
import styles from '../../../schools/school-homepage-blocks.module.css';

export function PrivateHomepagePreview({blocks}:{blocks:readonly SchoolHomepageBlock[]}){
  const [phone,setPhone]=useState(false);
  const id=useId();
  return <>
    <button type="button" className="button secondary" aria-pressed={phone} aria-controls={id}
      onClick={()=>setPhone(current=>!current)}>Phone-width preview</button>
    <div id={id} role="region" aria-label="Homepage sections preview" className={phone?styles.phonePreview:undefined}>
      <SchoolHomepageBlocks blocks={blocks} preview/>
    </div>
  </>;
}
