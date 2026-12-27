'use client';
import {useLayoutEffect} from 'react';
import {installPrivateHistoryConcealment} from '../../private-history';

export function OwnConferenceRetainedGuard(){
  useLayoutEffect(()=>installPrivateHistoryConcealment(window,document,'checking-own-conference-access'),[]);
  return <p id="checking-own-conference-access" className="workspace-main" role="status" hidden>Checking current conference access…</p>;
}
