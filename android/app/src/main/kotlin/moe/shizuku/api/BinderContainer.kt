package moe.shizuku.api

import android.os.IBinder
import android.os.Parcel
import android.os.Parcelable

/**
 * 与 Shizuku 服务端通信的标准 Parcelable 容器 (包名与类名必须严格为 moe.shizuku.api.BinderContainer)
 */
class BinderContainer : Parcelable {
    @JvmField
    var binder: IBinder? = null

    constructor(binder: IBinder?) {
        this.binder = binder
    }

    protected constructor(parcel: Parcel) {
        binder = parcel.readStrongBinder()
    }

    override fun describeContents(): Int = 0

    override fun writeToParcel(dest: Parcel, flags: Int) {
        dest.writeStrongBinder(binder)
    }

    companion object {
        @JvmField
        val CREATOR: Parcelable.Creator<BinderContainer> = object : Parcelable.Creator<BinderContainer> {
            override fun createFromParcel(source: Parcel): BinderContainer = BinderContainer(source)
            override fun newArray(size: Int): Array<BinderContainer?> = arrayOfNulls(size)
        }
    }
}

