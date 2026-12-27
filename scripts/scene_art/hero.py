"""Use Blender's sequencer to finish the provided welcome animation and poster."""
import bpy, sys, os
from pathlib import Path
root=Path.cwd()
out=root/'build/ArtProof'
s=bpy.context.scene
seq=s.sequence_editor_create()
clips=seq.strips
footage=clips.new_movie('LifeBoard • Dawn',str(Path(os.getenv('INPUT',root)).resolve()/'HeroWelcomeHighCompressMb.mp4'),1,1)
s.frame_start=1
s.frame_end=footage.frame_duration
s.render.fps=24
s.render.resolution_x=1928
s.render.resolution_y=1076
s.render.resolution_percentage=100
s.render.use_sequencer=True
s.render.use_compositing=False
s.view_settings.view_transform='AgX'
s.view_settings.look='AgX - Medium High Contrast'
s.view_settings.exposure=.4
footage.color_saturation=1.14
halo=clips.new_effect('Atmospheric glow','GLOW',channel=2,frame_start=1,input1=footage)
halo.threshold=.69
halo.boost_factor=.42
halo.blur_radius=10
halo.quality=2
s.render.image_settings.file_format='JPEG'
s.render.image_settings.quality=92
s.render.filepath=str(out/'HeroWelcomePoster.jpg')
bpy.ops.render.render(write_still=True)
if '--movie' in sys.argv:
    s.render.image_settings.media_type='VIDEO'
    s.render.image_settings.file_format='FFMPEG'
    s.render.ffmpeg.format='MPEG4'
    s.render.ffmpeg.codec='H264'
    s.render.ffmpeg.constant_rate_factor='MEDIUM'
    s.render.ffmpeg.ffmpeg_preset='REALTIME'
    s.render.ffmpeg.audio_codec='NONE'
    s.render.use_file_extension=False
    s.render.filepath=str(out/'HeroWelcomeHighCompressMb.mp4')
    bpy.ops.render.render(animation=True)
